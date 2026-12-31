# 2026-10-28 — ce qu'un n° de TVA dit d'une entreprise, pour remplir une fiche
# contact (Michael : « comme Billit et OkiOki, le n° de TVA va chercher l'adresse »).
#
#   VIES      → validité, nom et adresse du siège (`ClientLives`) ;
#   Recommand → l'entreprise reçoit-elle ses factures par Peppol ? (0208 puis
#               9925 en Belgique, comme à l'envoi : `SalesInvoicePeppol`).
#
# Chaque source peut manquer sans faire tomber l'autre : VIES saturé rend
# `found: nil`, Recommand non configuré rend `peppol: nil` (« on ne sait pas »).
# Mis en cache une journée : le même numéro tapé deux fois ne refrappe personne.
class VatLookup
  # Le magasin du `rate_limit` de la route API TVA : le cache de l'app (Solid
  # Cache en production), qu'un test remplace par une mémoire (le cache de
  # test est un null_store), comme `MessagingHub::WriteAction::Cadence`.
  module Cadence
    class << self
      attr_accessor :backend

      def increment(...) = (backend || Rails.cache).increment(...)
    end
  end

  CACHE_TTL = 1.day

  def self.call(vat_number, lives: ClientLives.new, recommand: nil)
    number = VatNumber.normalize(vat_number)
    return nil unless number && VatNumber.valid?(number)

    key = [ "vat_lookup/v1", number ]
    Rails.cache.read(key) || new(number, lives: lives, recommand: recommand).to_h.tap do |data|
      # Une source muette ne se garde pas : on réessaiera au prochain passage.
      Rails.cache.write(key, data, expires_in: CACHE_TTL) unless data[:found].nil? || data[:peppol].nil?
    end
  end

  def initialize(number, lives:, recommand:)
    @number = number
    @lives = lives
    @recommand = recommand
  end

  def to_h
    result = @lives.lookup(@number)
    address = peppol_address
    {
      vat_number: @number,
      found: result&.valid,
      name: result&.name,
      street: result&.street,
      postal_code: result&.postal_code,
      city: result&.city,
      country: @number[0, 2],
      peppol: address.nil? ? nil : address.present?,
      peppol_address: address.presence
    }
  end

  private

  # "" = vérifié, absent de Peppol ; nil = pas pu vérifier.
  def peppol_address
    client = recommand_client
    return nil unless client
    candidates = SalesInvoicePeppol.addresses_for(@number)
    return "" if candidates.empty?
    candidates.find { |candidate| client.verify_recipient(candidate)["isValid"] == true } || ""
  rescue RecommandClient::Error, SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError
    nil
  end

  def recommand_client
    return @recommand if @recommand
    return nil if RecommandConfig.api_key.blank? || RecommandConfig.api_secret.blank? || RecommandConfig.company_id.blank?
    RecommandClient.from_config(http: SalesInvoiceDelivery.default_http) # même transport (et même crochet de test) que l'envoi
  end
end
