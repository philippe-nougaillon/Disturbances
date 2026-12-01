# frozen_string_literal: true

module Assistant
  # Ce que l'assistant lit de la page Audit trail, réservée aux administrateurs : qui a créé, modifié ou supprimé quoi.
  class AuditTrailTool < Tool
    ACTIONS = %w[create update destroy].freeze
    # Attributs dont la valeur ne part jamais chez le modèle : seul le fait qu'ils ont changé est dit.
    HIDDEN_VALUES = /password|token|_ip\z/

    description "Compte et liste les changements enregistrés par l'application (page Audit trail, réservée aux administrateurs) : " \
                "date, auteur, type et numéro de la fiche, action (create, update, destroy) et attributs changés. Tous les filtres " \
                "sont facultatifs et se cumulent. Rend le total, le décompte par action et par type, et les #{ROWS} changements les " \
                "plus récents. Les mots de passe, jetons et adresses IP ne sont jamais donnés. Une clé « error » dit ce qu'il " \
                "faut demander à l'utilisateur."

    parameters do
      string :from, required: false, description: 'Premier jour de la période, au format AAAA-MM-JJ'
      string :to, required: false, description: 'Dernier jour de la période, inclus, au format AAAA-MM-JJ'
      string :author, required: false, description: "Nom, prénom ou adresse mail de l'auteur du changement"
      string :record_type, required: false, description: 'Type de fiche changée, par exemple User (compte) ou Source'
      string :action, required: false, enum: ACTIONS, description: 'Action : create (création), update (modification), destroy (suppression)'
    end

    def self.available_to?(user)
      AuditPolicy.new(user, :audit).index?.present?
    end

    def name
      'audit_trail'
    end

    def execute(from: nil, to: nil, author: nil, record_type: nil, action: nil)
      first, last = period(from, to)
      audits = within(Audited::Audit.all, 'DATE(audits.created_at)', first, last)
      if author.present?
        found = UsersTool.matching(User.all, author).limit(SUGGESTIONS + 1).to_a
        raise Refusal, "« #{author} » ne correspond à aucun compte." if found.empty?
        if found.many?
          raise Refusal, "Plusieurs comptes correspondent à « #{author} » : #{found.first(SUGGESTIONS).map(&:email).to_sentence}. " \
                         "Demandez à l'utilisateur de préciser."
        end

        audits = audits.where(user_id: found.first.id)
      end
      if record_type.present?
        audits = audits.where(auditable_type: spellings_of(record_type, Audited::Audit.distinct.pluck(:auditable_type), 'types de fiche connus'))
      end
      audits = audits.where(action: one_of(action, ACTIONS, 'une action connue')) if action.present?

      total = audits.count
      { total: total, by_action: audits.group(:action).count, by_record_type: audits.group(:auditable_type).count,
        complete_list: total <= ROWS, changes: audits.includes(:user).reorder(id: :desc).limit(ROWS).map { |audit| line(audit) } }
    end

    private

    def line(audit)
      { at: timestamp(audit.created_at), by: audit.user.try(:email), record_type: audit.auditable_type,
        record_id: audit.auditable_id, action: audit.action, changed: changed(audit) }.compact
    end

    def changed(audit)
      audit.audited_changes.to_h.filter_map do |attribute, change|
        next "#{attribute} (valeur masquée)" if attribute.to_s.match?(HIDDEN_VALUES)

        before, after = audit.action == 'update' ? Array(change) : [nil, change]
        next if before.blank? && after.blank?

        before, after = [before, after].map { |value| value.to_s.truncate(120) }
        audit.action == 'update' ? "#{attribute} : « #{before} » devient « #{after} »" : "#{attribute} : « #{after} »"
      end
    end
  end
end
