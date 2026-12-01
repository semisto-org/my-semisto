# Administratio — la déclaration TVA d'un trimestre au FORMAT INTERVAT (audit
# comptable 2026-10-20, priorité 5). Intervat accepte un fichier XML au lieu de
# la saisie grille par grille : « Déposer une déclaration » → « Charger un
# fichier ». Le fichier suit le schéma VATConsignment du SPF Finances (espaces
# de noms `VATConsignment` et `InputCommon`), sur le modèle du module OCA
# `l10n_be_mis_reports_xml` :
#
#   <VATConsignment VATDeclarationsNbr="1">
#     <VATDeclaration SequenceNumber="1">
#       <Declarant> numéro de TVA, nom, adresse, courriel, téléphone
#       <Period> trimestre et année
#       <Data> une <Amount GridNumber="3">1234.56</Amount> par grille non nulle
#       <ClientListingNihil> au 4e trimestre seulement : YES quand le listing
#                            clients de l'année n'a aucun client (`ClientListing`)
#       <Ask Restitution="YES|NO" Payment="YES|NO"/>
#
# Intervat valide le fichier au chargement et montre la déclaration avant
# l'envoi : rien ne part sans la confirmation de la personne.
class VatReturnIntervat
  NS = "http://www.minfin.fgov.be/VATConsignment".freeze
  NS_COMMON = "http://www.minfin.fgov.be/InputCommon".freeze

  attr_reader :vat_return, :restitution, :payment_form, :client_listing_nihil

  def initialize(vat_return, restitution: false, payment_form: false, client_listing_nihil: :auto)
    @vat_return = vat_return
    @restitution = restitution
    @payment_form = payment_form
    @client_listing_nihil = client_listing_nihil
  end

  def structure = vat_return.structure
  def quarter = vat_return.quarter

  # Ce qui empêche de produire un fichier valable (clés i18n), vide si tout va.
  def missing
    list = []
    list << :franchise if structure.nil? || structure.franchise?
    list << :vat_number if structure && structure.vat_digits.size != 10
    list << :address if structure && structure.postal_parts[:post_code].blank?
    list
  end

  def ready? = missing.empty?

  def filename = "tva-#{structure.vat_digits}-#{quarter.year}-T#{quarter.number}.xml"

  def to_xml
    address = structure.postal_parts
    Nokogiri::XML::Builder.new(encoding: "UTF-8") do |xml|
      xml.VATConsignment("xmlns" => NS, "xmlns:common" => NS_COMMON, "VATDeclarationsNbr" => "1") do
        xml.VATDeclaration("SequenceNumber" => "1") do
          xml.Declarant do
            xml["common"].VATNumber structure.vat_digits
            xml["common"].Name structure.name
            xml["common"].Street address[:street] if address[:street].present?
            xml["common"].PostCode address[:post_code]
            xml["common"].City address[:city]
            xml["common"].CountryCode "BE"
            xml["common"].EmailAddress structure.email if structure.email.present?
            xml["common"].Phone phone if phone.present?
          end
          xml.Period do
            xml.Quarter quarter.number.to_s
            xml.Year quarter.year.to_s
          end
          xml.Data do
            vat_return.grids.each do |grid, cents|
              xml.Amount(format("%.2f", cents / 100.0), "GridNumber" => grid.to_i.to_s)
            end
          end
          xml.ClientListingNihil(listing_nihil? ? "YES" : "NO") if quarter.number == 4
          xml.Ask("Restitution" => yes_no(restitution && vat_return.balance.negative?), "Payment" => yes_no(payment_form))
        end
      end
    end.to_xml
  end

  private

  def yes_no(flag) = flag ? "YES" : "NO"

  # Le listing de l'année est-il néant ? Calculé (`:auto`), sauf valeur imposée.
  def listing_nihil?
    return client_listing_nihil unless client_listing_nihil == :auto
    ClientListing.new(vat_return.hub, quarter.year, structure: structure).nihil?
  end

  # Chiffres seulement, « +32 » devient « 0032 ».
  def phone = structure.phone.to_s.sub(/\A\s*\+/, "00").gsub(/\D/, "")
end
