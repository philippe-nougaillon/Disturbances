module AssistantHelper
  # Une recherche de l'assistant, dite avec les mots des pages : « Perturbations — du : 01/11/2026 ; gare : Strasbourg ».
  # Les filtres sont rangés dans l'ordre de leurs libellés (config/locales/fr.yml), quel que soit celui du modèle.
  def search_summary(search)
    labels = t('assistant.parameters')
    filters = search[:arguments].sort_by { |name, _| labels.keys.index(name.to_sym) || labels.size }.map do |name, value|
      label = labels.fetch(name.to_sym, name.to_s)
      value == true ? label : "#{label} : #{search_value(name.to_s, value)}"
    end
    [t("assistant.tools.#{search[:tool]}", default: search[:tool].to_s), filters.join(' ; ').presence].compact.join(' — ')
  end

  private

  def search_value(name, value)
    return t("assistant.groupings.#{value}", default: value.to_s) if name == 'group_by'
    return t("assistant.rankings.#{value}", default: value.to_s) if name == 'rank_by'
    return l(Date.iso8601(value.to_s)) if %w[from to].include?(name)

    value.to_s
  rescue Date::Error
    value.to_s
  end
end
