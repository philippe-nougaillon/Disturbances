require 'rails_helper'
require_relative '../../support/sample_records'

# Les outils des pages réservées aux administrateurs : sources, utilisateurs, audit trail.
RSpec.describe "Outils des pages d'administration" do
  include ActiveSupport::Testing::TimeHelpers
  include SampleRecords

  let(:admin) { create_user(admin: true, nom: 'Durand', prénom: 'Alice', email: 'alice.durand@example.test') }
  let(:member) { create_user(nom: 'Martin', prénom: 'Bob', email: 'bob.martin@example.test') }
  let(:strasbourg) { create_source(gare: 'Strasbourg', sens: 'Départ', url: 'https://www.ter.sncf.com/grand-est/strasbourg-87212027') }
  let(:saverne) { create_source(gare: 'Saverne', sens: 'Arrivée') }

  around { |example| travel_to(Time.zone.local(2026, 11, 30, 12, 0)) { example.run } }

  # ==================== TESTS CRITIQUES ====================
  # Les pages Sources, Utilisateurs et Audit trail sont fermées aux utilisateurs : leurs outils aussi, même appelés de force.

  it "ne sont proposés qu'à un administrateur, comme les pages qu'ils reprennent (critique)" do
    [Assistant::SourcesTool, Assistant::UsersTool, Assistant::AuditTrailTool].each do |tool|
      expect(tool.available_to?(admin)).to be true
      expect(tool.available_to?(member)).to be false
    end
  end

  it 'refusent de répondre à un utilisateur, même appelés de force (critique)' do
    strasbourg
    admin

    [Assistant::SourcesTool, Assistant::UsersTool, Assistant::AuditTrailTool].each do |tool|
      expect(tool.new(member).call).to eq(error: Assistant::Tool::NOT_ALLOWED)
    end
  end

  it "ne donnent ni mot de passe, ni jeton, ni adresse IP à l'administrateur qui lit les audits (critique)" do
    Audited.audit_class.as_user(admin) do
      member.update!(password: 'nouveau-mot-de-passe', password_confirmation: 'nouveau-mot-de-passe', current_sign_in_ip: '203.0.113.7',
                     reset_password_token: 'jeton-secret', nom: 'Martin-Dupont')
    end

    result = Assistant::AuditTrailTool.new(admin).call(action: 'update')

    expect(result[:changes].first[:changed]).to include('encrypted_password (valeur masquée)', 'current_sign_in_ip (valeur masquée)',
                                                        'reset_password_token (valeur masquée)', 'nom : « Martin » devient « Martin-Dupont »')
    expect(result.to_json).not_to include('203.0.113.7', 'jeton-secret', member.reload.encrypted_password)
  end

  # ==================== /TESTS CRITIQUES ====================

  describe Assistant::SourcesTool do
    let(:tool) { described_class.new(admin) }

    before do
      strasbourg.update_columns(collected_at: 4.minutes.ago)
      saverne.update_columns(collected_at: 25.minutes.ago)
      create_source(gare: 'Colmar', sens: 'Départ')
      member.sources << saverne
    end

    it 'donne chaque source avec sa dernière collecte, son retard et ceux qui la suivent' do
      expect(tool.call).to eq(
        total: 3, complete_list: true,
        sources: [{ station: 'Colmar', direction: 'Départ', late: true },
                  { station: 'Saverne', direction: 'Arrivée', last_collected_at: '2026-11-30 11:35', minutes_since_collection: 25, late: true,
                    followed_by: ['MARTIN Bob'] },
                  { station: 'Strasbourg', direction: 'Départ', last_collected_at: '2026-11-30 11:56', minutes_since_collection: 4, late: false }]
      )
    end

    it "ne garde que les collectes en retard, ou qu'une gare, dont il donne alors l'adresse" do
      expect(tool.call(late_only: true)[:sources].pluck(:station)).to eq %w[Colmar Saverne]
      expect(tool.call(station: 'strasbourg')[:sources]).to eq [{ station: 'Strasbourg', direction: 'Départ', last_collected_at: '2026-11-30 11:56',
                                                                  minutes_since_collection: 4, late: false,
                                                                  url: 'https://www.ter.sncf.com/grand-est/strasbourg-87212027' }]
      expect(tool.call(station: 'Marseille')[:error]).to eq '« Marseille » est introuvable parmi les gares des sources.'
    end
  end

  describe Assistant::UsersTool do
    let(:tool) { described_class.new(admin) }

    before do
      admin
      member.sources << saverne
      create_user(nom: 'Petit', prénom: 'Chloé', email: 'chloe.petit@example.test')
    end

    it 'donne ce que la page Utilisateurs montre : nom, adresse, rôle et gares suivies' do
      result = tool.call

      expect(result).to include(total: 3, admins: 1, complete_list: true)
      expect(result[:users]).to include({ name: 'MARTIN Bob', email: 'bob.martin@example.test', admin: false, stations: ['Saverne (Arrivée)'] },
                                        { name: 'DURAND Alice', email: 'alice.durand@example.test', admin: true })
      expect(result.to_json).not_to include('encrypted_password', 'sign_in', admin.encrypted_password)
    end

    it 'cherche par nom, prénom ou adresse, et filtre sur le rôle ou la gare suivie' do
      expect(tool.call(person: 'bob martin')[:users].pluck(:name)).to eq ['MARTIN Bob']
      expect(tool.call(person: 'chloe.petit')[:users].pluck(:email)).to eq ['chloe.petit@example.test']
      expect(tool.call(admin: true)[:users].pluck(:name)).to eq ['DURAND Alice']
      expect(tool.call(admin: false)).to include(total: 2, admins: 0)
      expect(tool.call(station: 'Saverne')[:users].pluck(:name)).to eq ['MARTIN Bob']
      expect(tool.call(person: 'Inconnu')[:error]).to eq '« Inconnu » ne correspond à aucun compte.'
    end
  end

  describe Assistant::AuditTrailTool do
    let(:tool) { described_class.new(admin) }

    before do
      Audited.audit_class.as_user(admin) do
        @metz = create_source(gare: 'Metz')
        @metz.update!(gare: 'Metz-Ville')
      end
      Audited.audit_class.as_user(member) { create_source(gare: 'Nancy') }
      Audited::Audit.where(auditable_type: 'Source', action: 'update').update_all(created_at: Time.zone.local(2026, 10, 15, 12))
    end

    it 'compte les changements par action et par type, et liste les plus récents avec leur auteur' do
      result = tool.call(record_type: 'Source')

      expect(result).to include(total: 3, by_action: { 'create' => 2, 'update' => 1 }, by_record_type: { 'Source' => 3 }, complete_list: true)
      expect(result[:changes].first).to include(by: 'bob.martin@example.test', record_type: 'Source', action: 'create')
      expect(result[:changes].first[:changed]).to include('gare : « Nancy »')
      expect(result[:changes].find { |change| change[:action] == 'update' })
        .to include(at: '2026-10-15 12:00', by: 'alice.durand@example.test', record_id: @metz.id, changed: ['gare : « Metz » devient « Metz-Ville »'])
    end

    it "filtre sur la période, l'auteur, le type et l'action, comme la page" do
      expect(tool.call(from: '2026-10-15', to: '2026-10-15')).to include(total: 1, by_action: { 'update' => 1 })
      expect(tool.call(record_type: 'Source', author: 'bob')).to include(total: 1)
      expect(tool.call(record_type: 'source', action: 'create')).to include(total: 2)
      expect(tool.call(author: 'Inconnu')[:error]).to eq '« Inconnu » ne correspond à aucun compte.'
      expect(tool.call(author: 'example.test')[:error]).to start_with('Plusieurs comptes correspondent à « example.test » : ')
      expect(tool.call(record_type: 'Facture')[:error]).to start_with('« Facture » est introuvable parmi les types de fiche connus.')
    end
  end
end
