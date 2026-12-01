source "https://rubygems.org"
git_source(:github) { |repo| "https://github.com/#{repo}.git" }

ruby "4.0.10"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.4"

# The original asset pipeline for Rails [https://github.com/rails/sprockets-rails]
gem "sprockets-rails"

# Use pg as the database for Active Record
gem "pg", "~> 1.1"

# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"

# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"

# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"

# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"

# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem "jbuilder"

# Use Redis adapter to run Action Cable in production
# gem "redis", "~> 4.0"

# Use Kredis to get higher-level data types in Redis [https://github.com/rails/kredis]
# gem "kredis"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
# gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
# gem "tzinfo-data", platforms: %i[ mingw mswin x64_mingw jruby ]

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Use Sass to process CSS
# gem "sassc-rails"

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
# gem "image_processing", "~> 1.2"

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ]

  # RSpec
  gem "rspec-rails", "~> 8.1"
  gem "dotenv-rails"
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"

  # Add speed badges [https://github.com/MiniProfiler/rack-mini-profiler]
  # gem "rack-mini-profiler"

  # Speed up commands on slow machines / big apps [https://github.com/rails/spring]
  # gem "spring"

  # Annotations de schéma en tête des modèles (successeur maintenu de la gem annotate, arrêtée avant Rails 8)
  gem "annotaterb", "~> 4.26"
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "capybara"

  # Coupe le réseau pendant les tests : l'assistant y parle à un Mistral simulé, jamais au vrai.
  gem "webmock"
end

gem 'net-http'
gem 'httparty'
gem 'kaminari'

# XLSX sheet
gem 'spreadsheet'
gem 'yaml_db'

# Flexible authentication solution for Rails with Warden.
gem 'devise'

gem "tailwindcss-rails", "~> 3.3"

# Minimal authorization through OO design and pure Ruby classes
gem "pundit", "~> 2.5"

# Audited (formerly acts_as_audited) is an ORM extension that logs all changes to your Rails models.
gem "audited", "~> 5.8"

gem "active_decorator", "~> 1.6"

# Versioned database views for Rails
gem "scenic", "~> 1.9"

gem 'page_title_helper'
gem "tanakai", "~> 1.7"
# Tanakai 1.7.5 lit le champ interne @server_url du client HTTP de Selenium, disparu à partir de
# selenium-webdriver 4.46 : le scraper s'arrête alors à la première gare (« undefined method 'port' for nil »).
gem "selenium-webdriver", "< 4.46"
# Tanakai charge ostruct sans la déclarer : depuis Ruby 4.0, ce n'est plus une gem par défaut.
gem "ostruct"

gem "whenever", "~> 1.1"

gem "discard", "~> 2.0"

gem 'exception_notification'
gem "mailgun-ruby", "~> 1.4"

# Client des modèles de langage : l'assistant interroge Mistral par cette gem (elle demande Ruby 3.2 ou plus).
gem "ruby_llm", "~> 2.1.1"
# Met en forme le Markdown des réponses de l'assistant (titres, listes, tableaux).
gem "redcarpet", "~> 3.6"
