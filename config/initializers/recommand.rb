# frozen_string_literal: true

# 2026-10-27 — Recommand.eu (point d'accès Peppol, API REST) remplace Billit pour
# l'envoi et la réception des factures (Michael : « les factures PDF seront
# générées directement dans Administratif ; tout est faisable par API »).
#
# Les clés sont lues depuis `Rails.application.credentials.recommand.*` OU depuis
# les variables d'environnement. Le secret n'est jamais écrit en dur ni loggé : il
# voyage en en-tête Basic, jamais dans une URL.
#
# → Pour activer (Coolify) : RECOMMAND_API_KEY, RECOMMAND_API_SECRET,
#   RECOMMAND_COMPANY_ID (l'identifiant « c_… » de Semisto chez Recommand) ;
#   RECOMMAND_BASE_URL est optionnel. Une équipe « playground » a ses propres
#   clés : rien n'y part sur le vrai réseau Peppol.
module RecommandConfig
  DEFAULT_BASE_URL = "https://app.recommand.eu"

  module_function

  def api_key    = from_credentials(:api_key)    || ENV["RECOMMAND_API_KEY"].presence
  def api_secret = from_credentials(:api_secret) || ENV["RECOMMAND_API_SECRET"].presence
  def company_id = from_credentials(:company_id) || ENV["RECOMMAND_COMPANY_ID"].presence
  def base_url   = from_credentials(:base_url)   || ENV["RECOMMAND_BASE_URL"].presence || DEFAULT_BASE_URL

  def configured? = api_key.present? && api_secret.present? && company_id.present?

  def from_credentials(key)
    Rails.application.credentials.dig(:recommand, key).presence
  rescue StandardError
    nil
  end
end

module Recommand
  def self.configured? = RecommandConfig.configured?
end
