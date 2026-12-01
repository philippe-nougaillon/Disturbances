# Texte de la charge utile de l'API (information_payload) dans les exports XLS.
#
# L'export a toujours écrit ce que Ruby affichait pour un Hash : {"track"=>"6", "events"=>[...]}.
# Depuis Ruby 3.4, Hash#inspect ajoute des espaces ({"track" => "6"}) : ce service garde l'ancienne
# écriture, pour que la colonne ne change pas sous les yeux de ceux qui la relisent ou la retraitent.
class PayloadText < ApplicationService
  def initialize(payload)
    @payload = payload
  end

  def call
    @payload.is_a?(Hash) || @payload.is_a?(Array) ? compact_inspect(@payload) : @payload.to_s
  end

  private

  def compact_inspect(value)
    case value
    when Hash then "{#{value.map { |key, item| "#{compact_inspect(key)}=>#{compact_inspect(item)}" }.join(', ')}}"
    when Array then "[#{value.map { |item| compact_inspect(item) }.join(', ')}]"
    else value.inspect
    end
  end
end
