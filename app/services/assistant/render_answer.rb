# frozen_string_literal: true

module Assistant
  # Rend le Markdown écrit par le modèle : jamais son HTML, ni image, ni lien.
  class RenderAnswer < ApplicationService
    TAGS = %w[p br strong em del h1 h2 h3 h4 h5 h6 ul ol li hr blockquote code pre table thead tbody tr th td].freeze
    EXTENSIONS = { lax_spacing: true, no_intra_emphasis: true, tables: true, fenced_code_blocks: true, strikethrough: true }.freeze

    def initialize(text)
      @text = text.to_s
    end

    def call
      renderer = Redcarpet::Render::HTML.new(escape_html: true, no_images: true, no_links: true, hard_wrap: true)
      # Un trait collé sous une ligne de texte en ferait un titre.
      html = Redcarpet::Markdown.new(renderer, EXTENSIONS).render(@text.gsub(/(?:^-{3,}[ \t]*(?:\n|\z))+/, "\n---\n"))
      ActionController::Base.helpers.sanitize(html, tags: TAGS, attributes: [])
    end
  end
end
