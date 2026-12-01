# Administratio — le LISTING ANNUEL DES CLIENTS ASSUJETTIS (audit comptable
# 2026-10-20, priorité 5). Chaque année, pour le 31 mars, un assujetti belge
# déclare à Intervat, client par client, ce qu'il a facturé l'année précédente
# à chaque client assujetti BELGE dès que le total atteint 250 € hors TVA :
# chiffre d'affaires (HTVA) et TVA portée en compte.
#
# Ce qui compte, d'après la notice du SPF Finances :
#   • les recettes de l'année à 6, 12 ou 21 % (notes de crédit en moins) ;
#   • pas les opérations exemptées (article 44), pas les services intracom (ils
#     ont leur propre relevé), pas les cotisations, dons et subsides (hors champ) ;
#   • le client est celui de la recette (`contact`), identifié par son n° de TVA
#     belge (`NumeroTva`) ; un particulier n'y entre pas.
#
# Ce qui reste « à compléter » : les recettes taxées d'une organisation sans n°
# de TVA, ou venues de Billit sans client. Un particulier, lui, n'est pas
# signalé (une inscription Academy n'a rien à faire dans le listing).
#
# Aucun client : rien à déposer, et la déclaration du 4e trimestre le dit
# (`ClientListingNihil`, posé par `VatReturnIntervat`).
class ClientListing
  THRESHOLD_CENTS = 250_00
  NS = "http://www.minfin.fgov.be/ClientListingConsignment".freeze
  NS_COMMON = "http://www.minfin.fgov.be/InputCommon".freeze

  Client = Struct.new(:vat_number, :name, :contact, :turnover_cents, :vat_cents, :revenues, keyword_init: true) do
    def digits = NumeroTva.chiffres_belges(vat_number)
  end
  Missing = Struct.new(:label, :contact, :turnover_cents, :revenues, keyword_init: true)

  attr_reader :hub, :year, :structure

  def initialize(hub, year, structure: nil)
    @hub = hub
    @year = year.to_i
    @structure = structure || Structure.default_for(hub)
  end

  # Le listing de l'année N se dépose pour le 31 mars de N+1.
  def due_on = Date.new(year + 1, 3, 31)
  def range = Date.new(year, 1, 1).all_year
  def franchise? = structure.nil? || structure.franchise?

  # Les années qui ont des recettes, de la plus récente à la plus ancienne.
  def self.years_for(hub)
    first = hub.revenues.minimum(Arel.sql("COALESCE(date, created_at::date)"))&.year || Date.current.year
    (first..Date.current.year).to_a.reverse
  end

  # L'année à déposer par défaut : l'année civile écoulée.
  def self.default_year = Date.current.year - 1

  # Les clients à déclarer : n° de TVA belge valable, total ≥ 250 € HTVA.
  def clients
    @clients ||= by_customer.values.select { |c| c.turnover_cents >= THRESHOLD_CENTS }
                            .sort_by { |c| [ -c.turnover_cents, c.vat_number ] }
  end

  # Les clients assujettis sous le seuil (pour mémoire, non déclarés).
  def below_threshold
    by_customer.values.reject { |c| c.turnover_cents >= THRESHOLD_CENTS }.sort_by { |c| -c.turnover_cents }
  end

  def nihil? = clients.empty?
  def turnover_sum = clients.sum(&:turnover_cents)
  def vat_sum = clients.sum(&:vat_cents)

  # Les recettes taxées dont le client n'est pas identifié : une organisation
  # sans n° de TVA belge, ou une facture Billit sans client. Groupées par client.
  def missing
    @missing ||= taxable.reject { |r, _| customer_vat(r) }
                        .select { |r, _| to_identify?(r) }
                        .group_by { |r, _| r.contact || r.name.to_s.squish }
                        .map do |key, rows|
                          Missing.new(label: key.is_a?(Contact) ? key.display_name : key,
                                      contact: (key if key.is_a?(Contact)),
                                      turnover_cents: rows.sum { |_, slice| slice[:ht] }, revenues: rows.map(&:first))
                        end
                        .select { |m| m.turnover_cents.positive? }
                        .sort_by { |m| -m.turnover_cents }
  end

  # Ce qui empêche de produire le fichier (clés i18n), vide si tout va.
  def blockers
    list = []
    list << :franchise if franchise?
    list << :vat_number if structure && structure.vat_digits.size != 10
    list << :address if structure && structure.postal_parts[:post_code].blank?
    list << :nihil if list.empty? && nihil?
    list
  end

  def ready? = blockers.empty?

  def filename = "listing-clients-#{structure.vat_digits}-#{year}.xml"

  def to_xml
    address = structure.postal_parts
    Nokogiri::XML::Builder.new(encoding: "UTF-8") do |xml|
      xml["ns2"].ClientListingConsignment("xmlns" => NS_COMMON, "xmlns:ns2" => NS, "ClientListingsNbr" => "1") do
        xml["ns2"].ClientListing("SequenceNumber" => "1", "ClientsNbr" => clients.size.to_s,
                                 "DeclarantReference" => "#{structure.vat_digits}#{year}",
                                 "TurnOverSum" => amount(turnover_sum), "VATAmountSum" => amount(vat_sum)) do
          xml["ns2"].Declarant do
            xml.VATNumber structure.vat_digits
            xml.Name structure.name
            xml.Street address[:street] if address[:street].present?
            xml.PostCode address[:post_code]
            xml.City address[:city]
            xml.CountryCode "BE"
            xml.EmailAddress structure.email if structure.email.present?
            xml.Phone phone if phone.present?
          end
          xml["ns2"].Period year.to_s
          clients.each.with_index(1) do |client, index|
            xml["ns2"].Client("SequenceNumber" => index.to_s) do
              xml["ns2"].CompanyVATNumber(client.digits, "issuedBy" => "BE")
              xml["ns2"].TurnOver amount(client.turnover_cents)
              xml["ns2"].VATAmount amount(client.vat_cents)
            end
          end
        end
      end
    end.to_xml
  end

  private

  def amount(cents) = format("%.2f", cents / 100.0)
  def phone = structure.phone.to_s.sub(/\A\s*\+/, "00").gsub(/\D/, "")

  def revenues
    @revenues ||= begin
      scope = hub.revenues.for_period(range).where.not(status: "draft").includes(:lines, :contact)
      scope = scope.where(structure_id: structure.id) if structure
      scope.to_a
    end
  end

  # [recette, tranche] pour chaque tranche à 6/12/21 % hors champ exclu ; une
  # recette multi-taux se compte ligne par ligne.
  def taxable
    @taxable ||= revenues.reject { |r| VatReturn::OUT_OF_SCOPE_RUBRICS.include?(r.legal_rubric) }.flat_map do |r|
      slices = if r.multi_rate?
        r.lines.map { |l| { rate: l.vat_rate, ht: l.amount_excl_vat_cents.to_i, vat: l.vat_cents.to_i } }
      else
        [ { rate: r.vat_rate, ht: r.amount_excl_vat_cents.to_i, vat: r.vat_cents.to_i } ]
      end
      slices.select { |sl| VatReturn::RATE_GRIDS.key?(sl[:rate]) }.map { |sl| [ r, sl ] }
    end
  end

  def by_customer
    @by_customer ||= taxable.each_with_object({}) do |(r, slice), acc|
      vat = customer_vat(r) or next
      client = acc[vat] ||= Client.new(vat_number: vat, name: r.contact.display_name, contact: r.contact,
                                       turnover_cents: 0, vat_cents: 0, revenues: [])
      client.turnover_cents += slice[:ht]
      client.vat_cents += slice[:vat]
      client.revenues |= [ r ]
    end
  end

  # Le n° de TVA BELGE valable du client de la recette, sinon nil.
  def customer_vat(revenue)
    numero = NumeroTva.normalize(revenue.contact&.vat_number)
    numero if numero&.start_with?("BE") && NumeroTva.valid?(numero)
  end

  def to_identify?(revenue)
    contact = revenue.contact
    return revenue.billit_order_id.present? if contact.nil?
    # Une organisation étrangère (n° valable d'un autre pays) n'est pas un client
    # du listing belge ; une organisation sans n° (ou avec un n° faux) est à voir.
    etrangere = NumeroTva.valid?(contact.vat_number) && !NumeroTva.belge?(contact.vat_number)
    contact.kind == "organisation" && !etrangere
  end
end
