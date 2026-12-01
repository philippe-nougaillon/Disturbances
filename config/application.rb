require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Disturbances
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 7.0

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    config.time_zone = "Paris"
    config.i18n.default_locale = :fr

    # L'application n'a aucune pièce jointe : sans ce réglage, Rails 8 écrit à chaque démarrage (donc à chaque
    # passage du scraper) un avertissement réclamant la gem image_processing.
    config.active_storage.variant_processor = :disabled
    
    # config.eager_load_paths << Rails.root.join("extras")
  end
end
