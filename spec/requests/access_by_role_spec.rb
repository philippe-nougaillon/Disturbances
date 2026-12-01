require 'rails_helper'
require_relative '../support/sample_records'

# Parcours des pages et des écritures selon le rôle : visiteur, utilisateur, administrateur.
RSpec.describe 'Accès selon le rôle', type: :request do
  include Devise::Test::IntegrationHelpers
  include ActiveSupport::Testing::TimeHelpers
  include SampleRecords

  NOT_AUTHORIZED = "Vous n&#39;êtes pas autorisé à effectuer cette action."

  let(:admin) { create_user(admin: true) }
  let(:member) { create_user }
  let(:source) { create_source(gare: 'Saverne', sens: 'Départ') }
  let(:disturbance) { create_disturbance(source: source, train: '835017') }

  def expect_refused
    expect(response).to redirect_to(disturbances_path)
    follow_redirect!
    expect(response.body).to include(NOT_AUTHORIZED)
  end

  describe 'un visiteur' do
    it 'est renvoyé vers la connexion sur chaque page' do
      [root_path, disturbances_path, disturbance_path(disturbance), services_path, cancelled_path, status_path, stats_path,
       filters_path, sources_path, users_path, audits_path, sources_users_path].each do |path|
        get path
        expect(response).to redirect_to(new_user_session_path), "#{path} devrait renvoyer vers la connexion"
      end
    end

    it "n'obtient pas d'export sans être connecté" do
      get disturbances_path(format: :xls)
      expect(response).to have_http_status(:unauthorized)
    end

    it 'voit le formulaire de connexion' do
      get new_user_session_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Connexion', 'user[email]', 'user[password]', 'Se connecter')
    end

    it 'se connecte avec son mot de passe, puis se déconnecte' do
      post user_session_path, params: { user: { email: member.email, password: SampleRecords::SAMPLE_PASSWORD } }
      expect(response).to redirect_to(root_path)
      get root_path
      expect(response).to have_http_status(:ok)
      expect(member.reload.sign_in_count).to eq 1

      delete destroy_user_session_path
      get root_path
      expect(response).to redirect_to(new_user_session_path)
    end

    it 'reste dehors avec un mauvais mot de passe' do
      post user_session_path, params: { user: { email: member.email, password: 'pas le bon' } }
      expect(response).not_to be_redirect
      expect(response.body).to include('user[password]')
      get root_path
      expect(response).to redirect_to(new_user_session_path)
    end
  end

  describe 'un utilisateur' do
    before { sign_in member }

    it 'ouvre les pages communes' do
      [root_path, disturbances_path, disturbance_path(disturbance), services_path, cancelled_path, status_path, stats_path,
       filters_path, new_filter_path].each do |path|
        get path
        expect(response).to have_http_status(:ok), "#{path} répond #{response.status}"
      end
    end

    it "ne voit pas les liens d'administration dans le menu" do
      get root_path
      expect(response.body).to include('href="/filters"', 'Déconnexion')
      expect(response.body).not_to include('href="/sources"', 'href="/users"', 'href="/audits"', 'href="/sources_users"')
    end

    it "est refusé sur les pages d'administration" do
      link = SourcesUser.create!(source_id: source.id, user_id: admin.id)
      [sources_path, new_source_path, source_path(source), edit_source_path(source), users_path, new_user_path, user_path(admin),
       edit_user_path(admin), audits_path, sources_users_path, new_sources_user_path, sources_user_path(link),
       edit_sources_user_path(link), edit_disturbance_path(disturbance)].each do |path|
        get path
        expect(response).to redirect_to(disturbances_path), "#{path} devrait être refusé"
      end
      follow_redirect!
      expect(response.body).to include(NOT_AUTHORIZED)
    end

    it "ne peut rien écrire dans l'administration" do
      source
      disturbance
      admin

      expect { post sources_path, params: { source: { gare: 'Metz', sens: 'Départ', url: 'https://example.test/metz' } } }
        .not_to change(Source, :count)
      expect_refused
      expect { delete source_path(source) }.not_to change(Source, :count)
      patch source_path(source), params: { source: { gare: 'Changée' } }
      expect(source.reload.gare).to eq 'Saverne'

      expect { post users_path, params: { user: { email: 'intrus@example.test', password: 'secret12', password_confirmation: 'secret12' } } }
        .not_to change(User, :count)
      expect { delete user_path(admin) }.not_to change(User, :count)
      patch user_path(member), params: { user: { admin: true } }
      expect(member.reload.admin).to be false

      expect { post sources_users_path, params: { sources_user: { source_id: source.id, user_id: member.id } } }
        .not_to change(SourcesUser, :count)

      patch disturbance_path(disturbance), params: { disturbance: { train: '999999' } }
      expect_refused
      expect(disturbance.reload.train).to eq '835017'
    end

    it 'gère ses propres filtres' do
      expect { post filters_path, params: { filter: { user_id: member.id, name: 'Ligne 4', trains: '835000-835099;86381' } } }
        .to change(member.filters, :count).by(1)
      filter = member.filters.last
      expect(response).to redirect_to(filter_path(filter))
      follow_redirect!
      expect(response.body).to include('Filtre créé avec succès.', 'Ligne 4', '835000-835099;86381')

      get filters_path
      expect(response.body).to include('Ligne 4')
      get edit_filter_path(filter)
      expect(response).to have_http_status(:ok)

      patch filter_path(filter), params: { filter: { name: 'Ligne 4 bis' } }
      expect(response).to redirect_to(filter_path(filter))
      expect(filter.reload.name).to eq 'Ligne 4 bis'

      expect { delete filter_path(filter) }.to change(Filter, :count).by(-1)
      expect(response).to redirect_to(filters_path)
    end

    it 'doit se reconnecter après quatre heures sans activité' do
      get root_path
      expect(response).to have_http_status(:ok)

      travel(3.hours + 59.minutes) do
        get services_path
        expect(response).to have_http_status(:ok)
      end

      # Devise renvoie d'abord vers la page demandée, qui renvoie à son tour vers la connexion.
      travel(8.hours) do
        get services_path
        expect(response).to redirect_to(services_path)
        follow_redirect!
        expect(response).to redirect_to(new_user_session_path)
        follow_redirect!
        expect(response.body).to include('Votre session est expirée. Veuillez vous reconnecter pour continuer.')
      end
    end

    it "ne touche pas au filtre d'un autre" do
      other = Filter.create!(user: admin, name: 'Privé', trains: '835017')

      get filters_path
      expect(response.body).not_to include('Privé')
      [filter_path(other), edit_filter_path(other)].each do |path|
        get path
        expect(response).to redirect_to(disturbances_path)
      end
      patch filter_path(other), params: { filter: { name: 'Piraté' } }
      expect(other.reload.name).to eq 'Privé'
      expect { delete filter_path(other) }.not_to change(Filter, :count)
    end
  end

  describe 'un administrateur' do
    before { sign_in admin }

    it "ouvre les pages communes et les pages d'administration" do
      link = SourcesUser.create!(source_id: source.id, user_id: member.id)
      [root_path, disturbance_path(disturbance), edit_disturbance_path(disturbance), services_path, cancelled_path, status_path,
       stats_path, filters_path, sources_path, new_source_path, source_path(source), edit_source_path(source), users_path,
       new_user_path, user_path(member), edit_user_path(member), audits_path, sources_users_path, new_sources_user_path,
       sources_user_path(link), edit_sources_user_path(link)].each do |path|
        get path
        expect(response).to have_http_status(:ok), "#{path} répond #{response.status}"
      end
    end

    it "voit les liens d'administration dans le menu" do
      get root_path
      expect(response.body).to include('href="/sources"', 'href="/users"', 'href="/audits"', 'href="/sources_users"', 'href="/filters"')
    end

    it 'crée, modifie et supprime une source, avec sa trace dans les audits' do
      expect { post sources_path, params: { source: { gare: 'Metz', sens: 'Arrivée', url: 'https://example.test/metz' } } }
        .to change(Source, :count).by(1)
      created = Source.unscoped.order(:id).last
      expect(response).to redirect_to(source_path(created))
      expect(created).to have_attributes(gare: 'Metz', sens: 'Arrivée', url: 'https://example.test/metz')

      patch source_path(created), params: { source: { gare: 'Metz-Ville' } }
      expect(response).to redirect_to(source_path(created))
      expect(created.reload.gare).to eq 'Metz-Ville'

      audits = Audited::Audit.where(auditable_type: 'Source', auditable_id: created.id).order(:version)
      expect(audits.map(&:action)).to eq %w[create update]
      expect(audits.map(&:user)).to eq [admin, admin]
      expect(audits.last.audited_changes).to eq('gare' => ['Metz', 'Metz-Ville'])

      get audits_path(type: 'Source')
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(admin.email)
      expect(response.body.gsub('&#39;', "'")).to include("'Gare' modifié de 'Metz' à 'Metz-Ville'")

      expect { delete source_path(created) }.to change(Source, :count).by(-1)
      expect(response).to redirect_to(sources_path)
    end

    it 'crée un utilisateur qui peut se connecter, le modifie et le supprime' do
      expect do
        post users_path, params: { user: { nom: 'Martin', prénom: 'Zoé', email: 'zoe@example.test', admin: '0',
                                           password: 'secret-zoe', password_confirmation: 'secret-zoe' } }
      end.to change(User, :count).by(1)
      created = User.find_by!(email: 'zoe@example.test')
      expect(response).to redirect_to(user_path(created))
      expect(created.valid_password?('secret-zoe')).to be true
      expect(created.admin).to be false

      patch user_path(created), params: { user: { admin: '1', nom: 'Martin-Durand' } }
      expect(created.reload).to have_attributes(admin: true, nom: 'Martin-Durand')

      get users_path
      expect(response.body).to include('zoe@example.test')

      expect { delete user_path(created) }.to change(User, :count).by(-1)
      expect(response).to redirect_to(users_path)
    end

    it "refuse un utilisateur invalide et réaffiche le formulaire" do
      expect { post users_path, params: { user: { email: 'pas-un-mail', password: '1', password_confirmation: '1' } } }
        .not_to change(User, :count)
      expect(response).to have_http_status(422)
      expect(response.body).to include('Email n&#39;est pas valide')
    end

    it 'associe une source à un utilisateur, modifie puis supprime le lien' do
      other_source = create_source(gare: 'Colmar', sens: 'Arrivée')

      expect { post sources_users_path, params: { sources_user: { source_id: source.id, user_id: member.id } } }
        .to change(SourcesUser, :count).by(1)
      link = SourcesUser.find_by!(source_id: source.id, user_id: member.id)
      expect(response).to redirect_to(sources_user_path(link))
      expect(member.sources.to_a).to eq [source]

      get sources_user_path(link)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Saverne', member.nom)
      get sources_users_path
      expect(response.body).to include('Saverne', member.nom)

      patch sources_user_path(link), params: { sources_user: { source_id: other_source.id } }
      expect(response).to be_redirect
      expect(member.sources.reload.to_a).to eq [other_source]

      moved = SourcesUser.find_by!(source_id: other_source.id, user_id: member.id)
      expect { delete sources_user_path(moved) }.to change(SourcesUser, :count).by(-1)
      expect(response).to redirect_to(sources_users_path)
    end

    it 'corrige une perturbation' do
      patch disturbance_path(disturbance), params: { disturbance: { train: '835018', information: 'Corrigée à la main' } }
      expect(response).to redirect_to(disturbance_path(disturbance))
      expect(disturbance.reload).to have_attributes(train: '835018', information: 'Corrigée à la main')
      follow_redirect!
      expect(response.body).to include('Perturbation modifiée avec succès.', '835018', 'Corrigée à la main')
    end

    it "affiche la fiche d'une perturbation avec la charge utile de l'API" do
      detailed = create_disturbance(source: source, train: '835020', information: 'Régulation du trafic',
                                    information_payload: [{ 'events' => [{ 'description' => 'Régulation du trafic' }] }])
      get disturbance_path(detailed)
      expect(response.body).to include('835020', 'Saverne', 'Retard estimé de 10 min', '&quot;description&quot;: &quot;Régulation du trafic&quot;')
    end

    it "ne voit pas le filtre d'un autre, même administrateur" do
      other = Filter.create!(user: member, name: 'Privé', trains: '835017')
      get filter_path(other)
      expect(response).to redirect_to(disturbances_path)
    end
  end
end
