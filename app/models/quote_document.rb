# Vague DEVIS — LE DOCUMENT, tel qu'il se lit, quel que soit l'écran.
#
# Trois surfaces montrent le même devis : la fiche interne (Conceptio), la page
# du porteur (My Semisto) et le courriel qui l'y emmène. Écrire trois fois
# l'en-tête de l'émetteur et le bloc des conditions, c'était garantir qu'un jour
# l'IBAN change à un endroit et pas aux deux autres. Ce présentateur calcule ce
# qu'il y a à dire ; chaque surface l'habille à sa façon.
#
# Il ne décide de rien : les termes viennent du devis (figés à sa création), le
# délai de paiement des réglages du hub, l'identité de la structure émettrice.
class QuoteDocument
  def initialize(recording)
    @recording = recording
    @quote = recording.recordable
    @design = recording.bucket
  end

  attr_reader :quote, :recording

  def title = @recording.title
  def design = @design
  def issuer = @quote.issuer

  # L'identité de l'émetteur, ligne à ligne — dans l'ordre où on la lit sur un
  # document : qui, immatriculé sous quel numéro, où, joignable comment.
  def issuer_lines
    return [] if issuer.nil?
    lines = [ issuer.name ]
    lines << I18n.t("administratio.structures.enterprise_number_short", number: issuer.enterprise_number) if issuer.enterprise_number.present?
    lines.concat(issuer.postal_lines)
    lines << issuer.email if issuer.email.present?
    lines << issuer.phone if issuer.phone.present?
    lines
  end

  def iban = issuer&.iban.presence

  # Ces deux valeurs finissent en `href` dans un devis lu par un client. La
  # validation du modèle les garde déjà à l'écriture ; on refiltre à la LECTURE
  # parce qu'une donnée entrée avant la validation (ou par un import) ne repasse
  # pas par elle. Deux verrous sur un lien exécutable, ce n'est pas de trop.
  WEB_URL = %r{\Ahttps?://\S+\z}i

  def terms_url = safe_url(issuer&.terms_url)
  def website = safe_url(issuer&.website)

  def safe_url(raw)
    value = raw.to_s.strip
    value.match?(WEB_URL) ? value : nil
  end

  # Les conditions, en couples [libellé, valeur] — validité, acompte, paiement.
  # Une condition absente ne s'affiche pas : un devis sans acompte ne doit pas
  # porter la ligne « Acompte : 0 € ».
  def terms
    rows = []
    if @quote.valid_until
      rows << [ I18n.t("conceptio.quotes.terms.validity"),
                I18n.t("conceptio.quotes.terms.validity_value", date: I18n.l(@quote.valid_until, format: :long)) ]
    end
    if @quote.deposit?
      rows << [ I18n.t("conceptio.quotes.terms.deposit"),
                I18n.t("conceptio.quotes.terms.deposit_value",
                       percent: @quote.deposit_percent,
                       amount: format_amount(@quote.deposit_cents)) ]
    end
    if payment_days.positive?
      rows << [ I18n.t("conceptio.quotes.terms.payment"),
                I18n.t("conceptio.quotes.terms.payment_value", days: payment_days) ]
    end
    rows << [ I18n.t("conceptio.quotes.terms.iban"), iban ] if iban
    rows
  end

  def payment_days = @payment_days ||= ConceptioSettings.payment_days(@design.hub)

  # Ce qui manque pour qu'un devis parte proprement — dit à l'écran plutôt que
  # découvert par le porteur. Ni bloquant ni silencieux : un avertissement.
  def gaps
    missing = []
    missing << :issuer if issuer.nil?
    missing.concat(issuer.missing_for_quoting) if issuer
    missing << :lines if @quote.lines.none? && !@quote.from_legacy_amounts?
    missing << :unpriced if @quote.lines.any? { |line| line.unit_price_cents.to_i.zero? }
    missing
  end

  def format_amount(cents)
    ActiveSupport::NumberHelper.number_to_currency(cents / 100.0, unit: "€", format: "%n %u",
                                                   separator: ",", delimiter: " ")
  end
end
