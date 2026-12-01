require 'rails_helper'

RSpec.describe Assistant::RenderAnswer do
  it 'met en forme le Markdown du modèle : gras, listes et tableaux' do
    html = described_class.call("Il y a **12 relevés**.\n\n- Strasbourg\n- Saverne\n\n| Gare | Relevés |\n|---|---|\n| Strasbourg | 12 |")

    expect(html).to include('<strong>12 relevés</strong>', '<li>Strasbourg</li>', '<table>', '<th>Gare</th>', '<td>12</td>')
    expect(html).to be_html_safe
  end

  it "n'exécute ni n'affiche le HTML, les liens ou les images que le modèle écrirait (critique)" do
    html = described_class.call("<script>alert('x')</script> <img src=x onerror=alert(1)> [cliquez](https://exemple.test) ![image](https://exemple.test/a.png)")

    expect(html).not_to include('<script', '<img', '<a ', 'href=')
    expect(html).to include('&lt;script&gt;')
  end

  it 'rend une chaîne vide pour une réponse vide' do
    expect(described_class.call(nil)).to eq ''
  end
end
