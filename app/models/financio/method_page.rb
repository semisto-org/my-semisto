# v2 (F7) : « Comment lire ces chiffres » (`/app/finances/method`), jumeau de
# l'écran v1 `financio/methodology` (ISC-1550, ISC-1552) : les sources et leur
# fraîcheur (lues en base), le pont avec Administratif chiffré au centime, les
# conventions, ce que l'écran montre et ne montre pas, et le lexique.
module Financio
  class MethodPage < Screen
    M = "financio.methodology.show".freeze
    BRIDGE = [ [ :admin, :admin_ttc_cents, "" ], [ :vat, :vat_cents, "− " ], [ :unrealized, :unrealized_cents, "− " ],
               [ :future, :future_cents, "− " ], [ :lens, :lens_cents, "" ] ].freeze
    CONVENTIONS = %w[vat date realized structures poles autonomy projection].freeze
    SHOWS = %w[names km readonly no_bank donors].freeze
    GLOSSARY = %w[treasury result outstanding reconciliation common contribution semos beyond].freeze

    def as_json(*)
      { frame: frame_json, title: t("#{M}.title"), subtitle: t("#{M}.subtitle"), trust: trust_json, sources: sources_json, bridge: bridge_json,
        conventions: { title: t("#{M}.conventions.title"),
                       items: CONVENTIONS.map { { title: t("#{M}.conventions.#{_1}.title"), body: t("#{M}.conventions.#{_1}.body", months: months) } } },
        shows: { title: t("#{M}.shows.title"), items: SHOWS.map { t("#{M}.shows.#{_1}") } },
        accounts: { title: t("#{M}.accounts.title"), body: t("#{M}.accounts.body") },
        glossary: { title: t("#{M}.glossary.title"),
                    items: GLOSSARY.map { { term: t("#{M}.glossary.#{_1}.term"), definition: t("#{M}.glossary.#{_1}.definition") } } } }
    end

    private

    def months = financio_decimal(Financio::Settings.safety_months(hub), digits: 1)

    def trust_json
      return nil if scope.empty?

      overview = Financio::Overview.new(scope)
      { title: t("financio.home.show.trust.title"),
        items: [
          { value: financio_percent(overview.reconciled_ratio), label: t("financio.home.show.trust.reconciled") },
          { value: freshness.known? ? l(freshness.last_bank_movement_on, format: :short) : "–", label: t("financio.home.show.trust.last_statement") },
          { value: overview.expenses_without_document_count.to_s, label: t("financio.home.show.trust.missing_documents") },
          { value: financio_percent(overview.expenses_without_pole_ratio), label: t("financio.home.show.trust.without_pole") }
        ] }
    end

    def sources_json
      { title: t("#{M}.sources.title"),
        items: Financio::Sources.new(scope).all.map do |source|
          stale = source.last_on && (scope.today - source.last_on).to_i > Financio::Freshness::STALE_AFTER_DAYS
          { key: source.key.to_s, name: t("#{M}.sources.#{source.key}.name"), what: t("#{M}.sources.#{source.key}.what"),
            state: if source.last_on.nil? then "never" elsif stale then "stale" else "fresh" end,
            last: source.last_on ? t("#{M}.sources.last", date: l(source.last_on, format: :long)) : t("#{M}.sources.never") }
        end }
    end

    # Le pont, sans comptes : rien (v1).
    def bridge_json
      return nil if scope.empty?

      bridge = Financio::Reconciliation.new(scope)
      sides = { revenues: bridge.revenues, expenses: bridge.expenses }
      { title: t("#{M}.bridge.title"), intro: t("#{M}.bridge.intro", year: bridge.year), note: t("#{M}.bridge.note"),
        columns: { step: t("#{M}.bridge.step"), revenues: t("#{M}.bridge.revenues"), expenses: t("#{M}.bridge.expenses") },
        rows: BRIDGE.map do |key, attr, sign|
          { key: key.to_s, label: t("#{M}.bridge.steps.#{key}", year: bridge.year), total: key == :lens,
            **sides.transform_values { |side| cents = side.public_send(attr); "#{sign if cents.nonzero?}#{eur(cents)}" } }
        end }
    end
  end
end
