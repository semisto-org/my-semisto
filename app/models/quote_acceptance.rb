# Vague DEVIS (réponse 2 de Michael, 2026-08-12) — « Les deux chemins ouverts. »
#
# Le porteur accepte depuis sa page My Semisto ; l'équipe accepte pour un accord
# reçu par ailleurs (un mot en réunion, un courriel). DEUX portes, UNE écriture :
# ce fichier. Sans lui, la seconde porte aurait recopié la première — et le jour
# où la recette Administratio change de forme, l'une des deux aurait divergé en
# silence.
#
# L'idempotence est la garde qui compte : accepter deux fois ne dépose pas deux
# recettes (le lien `revenue_id` fait foi), et le premier chemin qui accepte
# fige la date et l'origine — un devis déjà accepté par le porteur ne se
# réattribue pas à l'équipe.
class QuoteAcceptance
  VIA = %w[holder team].freeze

  # #1160 — `on:` date un accord REÇU AILLEURS (un mot en réunion, un courriel
  # d'il y a trois semaines) : c'est le seul paramètre que l'API ajoute au geste.
  # Il ne déplace jamais une date déjà posée — `Quote#accept!` garde la première,
  # et c'est ce qui tient l'idempotence côté date comme côté recette.
  def self.call(recording, via:, actor: nil, on: nil)
    new(recording, via: via, actor: actor, on: on).call
  end

  def initialize(recording, via:, actor: nil, on: nil)
    @recording = recording
    @quote = recording.recordable
    @via = VIA.include?(via.to_s) ? via.to_s : "team"
    @actor = actor
    @on = on
  end

  def call
    already = @quote.accepted?
    @on ? @quote.accept!(on: @on) : @quote.accept!
    @quote.update!(accepted_via: @via) if @quote.accepted_via.blank?
    bill! unless @quote.revenue_id.present?
    trace! unless already
    @quote
  end

  private

  # ISC-522 — le devis accepté dépose UNE pièce dans Administratio, en brouillon :
  # Conceptio chiffre et fait signer, Administratio facture et encaisse.
  def bill!
    design = @recording.bucket
    revenue = Revenue.create!(
      hub: design.hub, project: design, name: @recording.title, date: Date.current,
      status: "draft", payment_method: "bank_transfer",
      vat_rate: @quote.vat_rate, amount_excl_vat_cents: @quote.subtotal_cents,
      category: I18n.t("conceptio.quotes.revenue_category")
    )
    @quote.update!(revenue_id: revenue.id)
  end

  # L'acceptation est un ÉVÉNEMENT du projet : elle doit se lire dans l'activité
  # du design, surtout quand elle vient du porteur — c'est-à-dire de quelqu'un
  # que l'équipe ne voit pas travailler.
  def trace!
    @recording.record_event!(actor: @actor || @recording.creator, action: "quote_accepted")
  end
end
