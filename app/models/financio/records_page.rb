# v2 (F3) : « Les pièces » (`/app/finances/records`), jumeau de l'écran v1
# `financio/pieces` (ISC-1527) : chaque recette et chaque dépense de la
# période, avec son justificatif, en lecture, 30 par page. Les filtres de la
# v1 (sorte, catégorie, pôle, frais communs) se choisissent ici dans l'écran :
# la catégorie parmi celles de la période, le pôle parmi ceux du hub, et
# « Sans pôle » (pour une dépense, ce sont les frais communs de la v1,
# `common=1`, qui reste lu pour les liens déjà donnés).
module Financio
  class RecordsPage < Screen
    P = "financio.pieces.index".freeze
    PER_PAGE = 30
    KINDS = %w[expenses revenues].freeze
    NONE = "none".freeze

    def initialize(period: nil, kind: nil, category: nil, pole: nil, common: nil, page: nil, **options)
      super(**options)
      @ledger = Financio::Ledger.new(scope, period: period)
      @kind = KINDS.include?(kind) ? kind : "expenses"
      # Les filtres sont des chaînes (un pôle peut venir en nombre d'un corps
      # JSON) : `category[a]=1` ou `pole[x]=3` ne filtrent rien et ne lèvent
      # pas, `page[]=2` revient à la première page.
      pole = pole.is_a?(Integer) ? pole.to_s : (pole if pole.is_a?(String))
      @category = category.presence if category.is_a?(String)
      @pole = hub.poles.find_by(id: pole) if pole.present? && pole != NONE
      @without_pole = @pole.nil? && (pole == NONE || (expenses? && common == "1"))
      @requested_page = page.to_s.to_i
    end

    def as_json(*)
      relationship = filtered
      count = relationship.count
      pages = [ (count.to_f / PER_PAGE).ceil, 1 ].max
      page = @requested_page.clamp(1, pages)
      { frame: frame_json, title: t("#{P}.title"), subtitle: t("#{P}.subtitle"), periods: periods_json(@ledger.period),
        kinds: KINDS.map { { key: _1, label: t("#{P}.kinds.#{_1}"), current: _1 == @kind } },
        filters: filters_json, summary: t("#{P}.summary", count: count, total: eur(relationship.sum(:amount_excl_vat_cents))),
        columns: columns_json, empty: t("financio.common.no_data"),
        records: relationship.limit(PER_PAGE).offset((page - 1) * PER_PAGE).map { record_json(_1) },
        pagination: { label: t("#{P}.pagination"), page: page, pages: pages, text: t("#{P}.page", page: page, pages: pages) } }
    end

    private

    def expenses? = @kind == "expenses"
    def base = expenses? ? @ledger.expense_records : @ledger.revenue_records

    def filtered
      relationship = base
      relationship = relationship.where(category: @category) if @category && @category != NONE
      relationship = relationship.where(category: [ nil, "" ]) if @category == NONE
      if @pole
        relationship = expenses? ? relationship.where(id: ExpensePole.where(pole_id: @pole.id).select(:expense_id)) : relationship.where(pole_id: @pole.id)
      elsif @without_pole
        relationship = expenses? ? relationship.where.missing(:expense_poles) : relationship.where(pole_id: nil)
      end
      relationship
    end

    def filters_json
      categories = base.unscope(:order, :includes).distinct.pluck(:category).map { _1.to_s.strip }.reject(&:empty?).uniq.sort
      { category: { label: t("#{P}.category"), all: t("financio.pieces.filters.all_categories"), current: @category || "",
                    options: [ { value: NONE, label: t("financio.common.unclassified") } ] + categories.map { { value: _1, label: _1 } } },
        pole: { label: t("#{P}.pole"), all: t("financio.pieces.filters.all_poles"), current: @pole ? @pole.id.to_s : (@without_pole ? NONE : ""),
                options: [ { value: NONE, label: t("financio.common.without_pole") } ] +
                         hub.poles.where(enabled: true).order(:position).map { { value: _1.id.to_s, label: _1.label } } },
        clear: t("#{P}.clear_filter") }
    end

    def columns_json
      { date: t("#{P}.date"), label: t("#{P}.label"), who: expenses? ? t("#{P}.supplier") : t("#{P}.client"), pole: t("#{P}.pole"),
        category: t("#{P}.category"), amount: t("#{P}.amount"), document: t("#{P}.document") }
    end

    def record_json(record)
      date = expenses? ? record.invoice_date : record.date
      poles = expenses? ? record.poles.to_a : [ record.pole ].compact
      who = expenses? ? (record.supplier_contact&.display_name || record.supplier) : record.contact&.display_name
      document = record.documents.first if record.documents.attached?
      { id: record.id, date: date ? l(date, format: :short) : "–", name: record.name.presence || "–", who: who.presence || "–",
        poles: poles.any? ? poles.map(&:label).join(", ") : t("financio.common.without_pole"),
        category: record.category.presence || t("financio.common.unclassified"), amount: eur(record.amount_excl_vat_cents),
        document: document && { label: t("#{P}.attached"), url: rails_blob_path(document, disposition: "inline", only_path: true) },
        missing: (t("#{P}.missing") unless document) }
    end
  end
end
