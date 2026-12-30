# v2 : le LISTING ANNUEL DES CLIENTS ASSUJETTIS (v1 `administratio/tva#listing`) pour
# l'écran React `/app/administration/vat/listing` : les clients à déclarer, ce qu'il
# reste à compléter, les clients sous le seuil, et de quoi dire pourquoi le fichier
# Intervat n'est pas prêt. Le calcul vit dans `ClientListing` ; le JSON des clients
# est celui de l'API `/administratio/vat/listing`, que cette vue partage.
class Administratio::ListingVue
  def self.client(c)
    { vat_number: c.vat_number, name: c.name, contact_id: c.contact&.id, turnover_cents: c.turnover_cents,
      vat_cents: c.vat_cents, revenue_ids: c.revenues.map(&:id) }
  end

  def self.json(listing)
    {
      year: listing.year, structure_id: listing.structure&.id, due_on: listing.due_on.iso8601,
      nihil: listing.nihil?, turnover_sum_cents: listing.turnover_sum, vat_sum_cents: listing.vat_sum,
      clients: listing.clients.map { |c| client(c) }, below_threshold: listing.below_threshold.map { |c| client(c) },
      missing: listing.missing.map do |m|
        { label: m.label, contact_id: m.contact&.id, turnover_cents: m.turnover_cents, revenue_ids: m.revenues.map(&:id) }
      end,
      ready: listing.ready?, blockers: listing.blockers.map(&:to_s)
    }
  end

  def initialize(hub:, structure:, annee:)
    @hub = hub
    @listing = ClientListing.new(hub, annee, structure: structure)
  end

  def as_json(*)
    self.class.json(@listing).merge(
      years: ClientListing.years_for(@hub),
      structure: (@listing.structure && { id: @listing.structure.id, nom: @listing.structure.name }),
      # Pourquoi le fichier n'est pas prêt, en français (« néant » n'est pas une panne).
      blocages: @listing.blockers.map { |k| I18n.t("administratio.tva.listing.blockers.#{k}", structure: @listing.structure&.name) },
      fichier: (Administratio::LiensReact.fichier_listing(year: @listing.year, structure_id: @listing.structure&.id) if @listing.ready?)
    )
  end
end
