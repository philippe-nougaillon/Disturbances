# frozen_string_literal: true

module Assistant
  # Ce que l'assistant lit de la page Filtres : les filtres de trains que l'utilisateur a enregistrés, les siens seulement.
  class SavedFiltersTool < Tool
    description "Donne les filtres de trains que l'utilisateur a enregistrés (page Filtres) : leur nom et les numéros de train " \
                "qu'ils retiennent. Ces filtres s'appliquent aux perturbations et aux suppressions par le paramètre saved_filter."

    def self.available_to?(user)
      FilterPolicy.new(user, Filter).index?.present?
    end

    def name
      'saved_filters'
    end

    def execute
      filters = @user.filters.order(:name).limit(ROWS + 1).map { |filter| { name: filter.name, trains: filter.trains } }
      { total: @user.filters.count, complete_list: filters.size <= ROWS, saved_filters: filters.first(ROWS) }
    end
  end
end
