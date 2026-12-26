source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.3"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use postgresql as the database for Active Record
gem "pg", "~> 1.7"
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
# JSON serializers for the private API [https://github.com/okuramasafumi/alba]
gem "alba"
# Tailwind CSS 4 via the standalone CLI [https://github.com/rails/tailwindcss-rails]
gem "tailwindcss-rails"
# Locale data + translations (incl. French ActiveRecord error messages) [https://github.com/svenfuchs/rails-i18n]
gem "rails-i18n"
# Web Push delivery (VAPID) for PWA notifications [https://github.com/pushpad/web-push]
gem "web-push"
# Error monitoring for Rails requests/jobs and Ruby exceptions [https://github.com/getsentry/sentry-ruby]
gem "sentry-ruby"
gem "sentry-rails"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Use the database-backed adapters for Rails.cache, Active Job, and Action Cable
gem "solid_cache"
gem "solid_queue"
gem "solid_cable"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
gem "image_processing", "~> 2.3"
# Depuis image_processing 2.0, la gem n'a PLUS aucune dépendance runtime : le
# backend ne vient plus par transitivité. L'app appelle `Vips::Image` en direct
# (BackgroundPyramid, ConceptTiles, DroneMetadata, NovaFiles) — cette dépendance
# était directe depuis toujours, elle n'était simplement jamais déclarée.
gem "ruby-vips"

# The nightly copy of the uploaded files to S3-compatible storage (app/services/file_backup.rb)
gem "aws-sdk-s3", "~> 1.200", require: false

# Extraction .docx pour Nova (app/services/nova_files.rb fait `require "zip"`).
# Sinon rubyzip n'arrive qu'en transitif de selenium-webdriver (group :test) → absent
# en prod (--without test) → boot KO (LoadError -- zip). Doit être une dép prod directe.
gem "rubyzip", "~> 3.7", require: "zip"
# ISC-268 — compression best-effort des PDF déposés dans My Semisto (parité legacy).
gem "hexapdf"
# CVE-2026-80212 / CVE-2026-80213 — la gem resolv livrée avec Ruby 3.3 (0.3.1)
# est vulnérable ; les aperçus de liens (LinkPreview::Fetcher) résolvent par elle
# des noms que n'importe quel membre peut choisir. 0.3.2 = le correctif de la
# série 3.3 ; à retirer quand l'image Ruby embarque au moins cette version.
gem "resolv", "~> 0.8.1"

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Load ENV vars from a local .env (e.g. ANTHROPIC_API_KEY for Nova) in dev/test
  gem "dotenv-rails"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "capybara"
  gem "selenium-webdriver"
end

gem "stripe", "~> 21.1"

# Lexxy — l'éditeur riche que 37signals a écrit pour Rails et qui succède à Trix
# (github.com/basecamp/lexxy). Relevé du DOM de LEUR chat le 2026-08-03 : leurs
# éléments sont `lexxy-editor`, `lexxy-toolbar`, `lexxy-toolbar-dropdown`,
# `lexxy-heading-dropdown`, `lexxy-link-dropdown` — ce n'est PAS Trix.
#
# Adoption SCOPÉE : `config.lexxy.override_action_text_defaults = false` en
# config/application.rb. Le gem remplacerait sinon `rich_text_area` PARTOUT (une
# trentaine de vues, tout Trix), ce que cette issue ne demande pas. Ici, seul le
# composer du chat appelle `lexxy_rich_text_area_tag`.
gem "lexxy", "~> 1.0.4"

gem "caxlsx", "~> 4.5"

# `csv` quitte les gems par défaut en Ruby 3.4 (bundled gem) : sans cette ligne,
# `require "csv"` (exports Palette/Plantation, rake mileage) casserait à la montée.
gem "csv"

gem "rqrcode", "~> 3.2"

# The calendar invitations received in the Mail space: iCalendar files and the
# rules of their series.
gem "icalendar", "~> 2.14"
gem "ice_cube", "~> 0.18"
