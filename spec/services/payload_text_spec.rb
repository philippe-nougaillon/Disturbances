require 'rails_helper'

RSpec.describe PayloadText do
  it "écrit un tableau de hachages comme Ruby l'affichait avant la version 3.4, sans espaces autour de =>" do
    payload = [{ 'track' => '6', 'events' => [{ 'name' => 'Delay', 'duration' => 5, 'isDeflected' => false, 'cause' => nil }],
                 'stopPlace' => { 'id' => '87212027', 'name' => 'Strasbourg' }, 'ratio' => 1.5 }]

    expect(described_class.call(payload)).to eq(
      '[{"track"=>"6", "events"=>[{"name"=>"Delay", "duration"=>5, "isDeflected"=>false, "cause"=>nil}], ' \
      '"stopPlace"=>{"id"=>"87212027", "name"=>"Strasbourg"}, "ratio"=>1.5}]'
    )
  end

  it 'garde les guillemets et les accents des textes' do
    expect(described_class.call('info' => 'Présence d\'un bagage "oublié"')).to eq('{"info"=>"Présence d\'un bagage \"oublié\""}')
  end

  it 'rend une chaîne vide sans charge utile, et le texte tel quel pour une valeur simple' do
    expect(described_class.call(nil)).to eq ''
    expect(described_class.call('texte')).to eq 'texte'
    expect(described_class.call([])).to eq '[]'
    expect(described_class.call({})).to eq '{}'
  end
end
