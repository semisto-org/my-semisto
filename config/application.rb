require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Terranova2026
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.eager_load_paths << Rails.root.join("extras")

    # Lexxy (l'éditeur riche de Basecamp, #597) est adopté SCOPÉ au chat.
    #
    # Par défaut, le gem alias `rich_text_area`, `rich_text_area_tag` et
    # `Tags::ActionText#render` vers ses équivalents Lexxy : une trentaine de
    # vues Trix (messages, documents, tâches, commentaires, fiches Academy…)
    # changeraient d'éditeur sans qu'on le demande, et sans qu'aucun relevé
    # Basecamp ne le justifie écran par écran. On coupe l'alias global ; le
    # composer du chat appelle `lexxy_rich_text_area_tag` explicitement.
    config.lexxy.override_action_text_defaults = false

    # Multilingue par conception ; seul le FR est livré en v1.
    config.i18n.default_locale = :fr
    config.i18n.available_locales = [ :fr, :en ]
    config.i18n.fallbacks = true
    config.time_zone = "Europe/Brussels"
  end
end
