# 2026-10-23 — « REMERCIER PATRICK » au bas d'un carnet (Michael) : le lecteur
# envoie 0,1 Semos de son portefeuille aux auteurs, partagés à parts égales
# (au centième : 3 auteurs reçoivent 4, 3 et 3 centièmes). Une fois par lecteur
# et par carnet : un merci, pas un compteur qu'on fait tourner.
#
# Chaque part est un transfert Semos ordinaire (`Semos::Transfer`) : mêmes
# règles (portefeuille actif, même hub, plancher), même email au destinataire,
# même trace dans l'historique. Un auteur sans portefeuille actif n'est pas
# remercié ; sa part va aux autres.
class CarnetThank < ApplicationRecord
  AMOUNT_CENTS = 10

  class Refused < StandardError; end

  belongs_to :carnet, inverse_of: :thanks
  scope_regime :hub, via: :carnet # ISC-204
  belongs_to :member

  # Les auteurs que ce lecteur peut remercier : ceux, autres que lui, dont le
  # portefeuille est actif dans le hub du sien.
  def self.recipients(notebook, reader)
    wallet = SemosAccount.wallet_of(reader)
    return [] unless wallet&.active?
    notebook.authors.reject { _1.id == reader.id }.select do |author|
      other = SemosAccount.wallet_of(author)
      other&.active? && other.hub_id == wallet.hub_id
    end
  end

  # Le partage au centième : le reste va aux premiers auteurs, dans l'ordre du carnet.
  def self.split(total, count)
    base, rest = total.divmod(count)
    Array.new(count) { |i| base + (i < rest ? 1 : 0) }
  end

  # Tout ou rien : le merci et ses transferts partent ensemble.
  def self.thank!(notebook, reader)
    raise Refused, I18n.t("carnets.thanks.errors.already") if exists?(carnet: notebook, member: reader)
    authors = recipients(notebook, reader)
    raise Refused, I18n.t("carnets.thanks.errors.no_recipient") if authors.empty?

    memo = I18n.t("carnets.thanks.memo", title: notebook.title.truncate(100))
    transaction do
      thank = create!(carnet: notebook, member: reader, amount_cents: AMOUNT_CENTS)
      authors.zip(split(AMOUNT_CENTS, authors.size)).each do |author, cents|
        next if cents.zero?
        Semos::Transfer.transfer!(from: reader, to: author, amount: format("%.2f", cents / 100.0), memo: memo)
      end
      thank
    end
  rescue ActiveRecord::RecordNotUnique
    raise Refused, I18n.t("carnets.thanks.errors.already")
  end

  def self.first_name(member) = member.name.to_s.split.first.presence || member.display_name
end
