# frozen_string_literal: true

module Assistant
  # Ce que l'assistant lit de la page Utilisateurs, réservée aux administrateurs : ce que la page montre, rien de plus.
  class UsersTool < Tool
    USERS = 50

    description "Donne les comptes de l'application (page Utilisateurs, réservée aux administrateurs) : nom, adresse mail, " \
                'administrateur ou non, et gares suivies avec leur sens. « total » compte les comptes retenus, « admins » ceux ' \
                "qui sont administrateurs. Une clé « error » dit ce qu'il faut demander à l'utilisateur."

    parameters do
      string :person, required: false, description: 'Nom, prénom ou adresse mail, entiers ou partiels'
      boolean :admin, required: false, description: 'true pour les seuls administrateurs, false pour les seuls autres comptes'
      string :station, required: false, description: "Nom d'une gare, pour ne garder que les comptes qui la suivent"
    end

    def self.available_to?(user)
      UserPolicy.new(user, User).index?.present?
    end

    def name
      'users'
    end

    def execute(person: nil, admin: nil, station: nil)
      users = self.class.matching(User.all, person)
      raise Refusal, "« #{person} » ne correspond à aucun compte." if person.present? && users.none?

      users = users.where(admin: flag(admin)) unless admin.nil? || admin.to_s.empty?
      if station.present?
        names = spellings_of(station, Source.unscoped.distinct.pluck(:gare), 'gares des sources')
        users = users.where(id: SourcesUser.where(source_id: Source.unscoped.where(gare: names).select(:id)).select(:user_id))
      end

      total = users.count
      { total: total, admins: users.where(admin: true).count, complete_list: total <= USERS,
        users: users.includes(:sources).limit(USERS).map { |user| line(user) } }
    end

    # Les comptes dont le nom, le prénom ou l'adresse mail contiennent chaque mot du texte.
    def self.matching(users, text)
      text.to_s.split.inject(users) do |found, word|
        found.where("CONCAT_WS(' ', users.nom, users.prénom, users.email) ILIKE ?", "%#{User.sanitize_sql_like(word)}%")
      end
    end

    private

    def line(user)
      { name: user.nom_prénom.strip, email: user.email, admin: user.admin,
        stations: user.sources.map { |source| "#{source.gare.to_s.strip} (#{source.sens})" }.presence }.compact
    end
  end
end
