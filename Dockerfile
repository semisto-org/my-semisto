# syntax=docker/dockerfile:1
# check=error=true;skip=SecretsUsedInArgOrEnv
# (skip ciblé : Coolify injecte TOUTES les variables d'app en ARG de build ;
#  sans lui, le lint BuildKit refuse l'image dès qu'une variable s'appelle
#  *_PASSWORD — c'est ce qui a cassé le redéploiement SMTP du 2026-07-09.)

# This Dockerfile is designed for production, not development. Usage :
#   docker build -t terranova .
#   docker run -d -p 80:80 -e RAILS_MASTER_KEY=<value from config/master.key> --name terranova terranova
# Déploiement : Coolify build depuis ce Dockerfile (bascule le service sur « Dockerfile »).
# L'entrypoint lance `./bin/rails db:prepare` au boot → les migrations passent
# automatiquement, dans le bon environnement (fin du bricolage pré-déploiement).

# Make sure RUBY_VERSION matches the Ruby version in .ruby-version / .tool-versions.
ARG RUBY_VERSION=3.3.14
FROM docker.io/library/ruby:$RUBY_VERSION-slim AS base

# Rails app lives here
WORKDIR /rails

# Install base packages (libvips pour image_processing, poppler-utils pour l'aperçu
# de la 1ʳᵉ page des PDF — ISC-366 : sans `pdftoppm`, ActiveStorage déclare le PDF
# non prévisualisable et le coffre retombe silencieusement sur l'icône de type ;
# postgresql-client pour pg ; ffmpeg pour la transcription des réunions — ISC-816 :
# l'audio déposé arrive en .m4a, .mp3, .ogg… et ni whisper.cpp ni sherpa-onnx ne
# lisent autre chose qu'un WAV PCM 16 kHz mono, que ffmpeg produit ;
# LibreOffice Writer sans interface pour convertir un .docx en PDF (OfficeToPdf), avec
# les polices de même chasse que Calibri, Cambria, Arial et Times, sans lesquelles
# la mise en page bouge, et celles de Semisto : Lato et EB Garamond)
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y curl ffmpeg fonts-crosextra-caladea fonts-crosextra-carlito fonts-ebgaramond fonts-lato fonts-liberation libjemalloc2 libreoffice-writer-nogui libvips poppler-utils postgresql-client python3 python3-pip && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

# Diarisation des réunions (ISC-824/825) — sherpa-onnx et numpy DANS l'image,
# pas dans un venv du volume : un venv n'est qu'un jeu de liens vers le Python
# de la machine qui l'a créé (`/usr/bin/python3` de l'hôte), et cette image
# n'avait aucun Python — le venv monté y était mort-né. Les MODÈLES, eux,
# restent au volume : ce sont eux les 620 Mio, et ils n'ont rien à faire dans
# une image reconstruite à chaque push. `--break-system-packages` : Debian
# marque son Python comme géré par l'OS, la consigne ne vaut pas ici.
RUN pip3 install --no-cache-dir --break-system-packages sherpa-onnx==1.13.6 numpy

# Set production environment
ENV RAILS_ENV="production" \
    TRANSCRIPTION_PYTHON="/usr/bin/python3" \
    BUNDLE_DEPLOYMENT="1" \
    BUNDLE_PATH="/usr/local/bundle" \
    BUNDLE_WITHOUT="development"

# v2 — l'app React (frontend/) se construit à part, avec Node, et seul son
# résultat (public/app, et le HTML dans build/spa) rejoint l'image : ni Node ni node_modules en production.
FROM docker.io/library/node:24-slim AS frontend
WORKDIR /frontend
COPY frontend/package.json frontend/package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY frontend/ ./
# Ce que le front importe hors de frontend/, en chemin relatif depuis /frontend :
# feuilles de style, polices et images de app/assets, Leaflet et PDF.js
# vendorisés, le helper que Tailwind lit pour ses classes (@source), et la
# table des noms d'emoji (celle de l'import Slack, lue aussi par la Messagerie).
COPY app/assets/ /app/assets/
COPY vendor/javascript/ /vendor/javascript/
COPY app/helpers/chat_formatting_helper.rb /app/helpers/
COPY config/emoji_shortcodes.json config/legacy_screen_paths.json config/legacy_query_params.json /config/
RUN mkdir -p /public && SPA_HTML_DIR=/build/spa npx vite build --outDir /public/app --emptyOutDir

# Throw-away build stage to reduce size of final image
FROM base AS build

# Install packages needed to build gems
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y build-essential git libpq-dev libyaml-dev pkg-config && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

# Install application gems
COPY Gemfile Gemfile.lock ./
RUN bundle install && \
    rm -rf ~/.bundle/ "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git && \
    bundle exec bootsnap precompile --gemfile

# Copy application code
COPY . .
COPY --from=frontend /public/app /rails/public/app
COPY --from=frontend /build/spa /rails/build/spa

# Precompile bootsnap code for faster boot times
RUN bundle exec bootsnap precompile app/ lib/

# Precompiling assets for production without requiring secret RAILS_MASTER_KEY
# (propshaft + tailwindcss:build via le hook assets:precompile de tailwindcss-rails).
RUN SECRET_KEY_BASE_DUMMY=1 ./bin/rails assets:precompile

# Final stage for app image
FROM base

# Copy built artifacts: gems, application
COPY --from=build "${BUNDLE_PATH}" "${BUNDLE_PATH}"
COPY --from=build /rails /rails

# Run and own only the runtime files as a non-root user for security
RUN groupadd --system --gid 1000 rails && \
    useradd rails --uid 1000 --gid 1000 --create-home --shell /bin/bash && \
    chown -R rails:rails db log storage tmp
USER 1000:1000

# Entrypoint prepares the database (crée/migre au boot via `db:prepare`).
ENTRYPOINT ["/rails/bin/docker-entrypoint"]

# Démarre Puma directement sur le PORT (défaut 3000), comme l'ancien Procfile —
# évite le port privilégié 80 de Thruster en non-root et tout mismatch de port
# côté Coolify. L'entrypoint lance db:prepare car la commande finit par
# `./bin/rails server`. (Thruster reste dispo via bin/thrust pour un futur passage.)
EXPOSE 3000
CMD ["./bin/rails", "server"]
