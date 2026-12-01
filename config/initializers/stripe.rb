# frozen_string_literal: true

# Stripe — encaissement en ligne des inscriptions Academio (mode TEST).
#
# Les clés sont lues depuis `Rails.application.credentials.stripe.*` OU depuis les
# variables d'environnement (`STRIPE_SECRET_KEY`, `STRIPE_PUBLISHABLE_KEY`,
# `STRIPE_WEBHOOK_SECRET`). Aucune clé n'est jamais écrite en dur ni loggée.
#
# La feature se dégrade PROPREMENT si Stripe n'est pas configuré : `Stripe.configured?`
# renvoie false, la page de paiement affiche « paiement bientôt disponible » et aucun
# appel réseau n'est tenté.
#
# → Pour activer : Michael ajoute ses clés de TEST, p. ex. via
#     bin/rails credentials:edit
#   avec :
#     stripe:
#       secret_key: sk_test_xxx
#       publishable_key: pk_test_xxx
#       webhook_secret: whsec_xxx
#   ou en exportant les variables d'environnement correspondantes.
module StripeConfig
  module_function

  def secret_key = from_credentials(:secret_key) || ENV["STRIPE_SECRET_KEY"].presence
  def publishable_key = from_credentials(:publishable_key) || ENV["STRIPE_PUBLISHABLE_KEY"].presence
  def webhook_secret = from_credentials(:webhook_secret) || ENV["STRIPE_WEBHOOK_SECRET"].presence

  # Configuré = de quoi encaisser côté serveur ET monter le Payment Element côté client.
  def configured? = secret_key.present? && publishable_key.present?

  def from_credentials(key)
    Rails.application.credentials.dig(:stripe, key).presence
  rescue StandardError
    nil
  end
end

Rails.application.config.after_initialize do
  Stripe.api_key = StripeConfig.secret_key if StripeConfig.secret_key.present?
end

# Sucre : `Stripe.configured?` utilisable directement dans les vues et contrôleurs.
module Stripe
  def self.configured? = StripeConfig.configured?
end
