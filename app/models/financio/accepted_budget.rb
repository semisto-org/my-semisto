# Étape 7 de la refonte (2026-10-17) — LE BUDGET ACCEPTÉ D'UN PROJET DE DESIGN.
#
# Les offres se préparent désormais dans le Semisto Designer : la version que
# le client accepte y est marquée « acceptée », et la carte du projet (l'outil
# « Semisto Designer ») en rapporte le budget à sa lecture. Les projets plus
# anciens ont leur devis dans Terranova. Les deux comptent, et le plus
# récemment accepté fait foi — une v2 remplace la v1, d'où qu'elle vienne.
# Montants HT, comme tout le reporting.
#
# 2026-10-24 (Michael) — un projet doit TOUJOURS pouvoir porter le montant de
# son devis, même sans carte du Designer : `projects.design_quote_cents`, saisi
# à la main sur le Reporting du projet. Une saisie est un choix explicite : elle
# prime sur ce qui est lu ailleurs, et se vide pour y revenir.
module Financio
  class AcceptedBudget
    Budget = Struct.new(:source, :cents, :version, :accepted_on, :url, :hours_min, :hours_max, keyword_init: true) do
      def designer? = source == :designer
      def manual? = source == :manual
      def planned_hours? = hours_max.to_f.positive?
    end

    # { project_id => Budget } pour les projets qui en ont un.
    def self.for_projects(ids)
      quotes = Quote.joins(:recording).where(recordings: { status: "active", bucket_id: ids }).where(status: "accepted")
                    .includes(:recording).map { |quote| [ quote.recording.bucket_id, from_quote(quote) ] }
      offers = Tool.where(project_id: ids, kind: "designer_map", enabled: true)
                   .filter_map { |tool| (budget = from_tool(tool)) && [ tool.project_id, budget ] }
      read = (quotes + offers).group_by(&:first)
                              .transform_values { |pairs| pairs.map(&:last).max_by { _1.accepted_on || Date.new(0) } }
      manual = Project.where(id: ids).where.not(design_quote_cents: nil).pluck(:id, :design_quote_cents)
                      .to_h { |id, cents| [ id, Budget.new(source: :manual, cents: cents) ] }
      read.merge(manual)
    end

    def self.from_quote(quote)
      Budget.new(source: :terranova, cents: quote.subtotal_cents, version: quote.version,
                 accepted_on: quote.accepted_on || quote.created_at.to_date)
    end

    def self.from_tool(tool)
      offer = tool.designer_card&.dig("offer")
      accepted = offer.is_a?(Hash) ? offer["accepted"] : nil
      return nil unless accepted.is_a?(Hash) && accepted["total_htva"].to_f.positive?

      Budget.new(source: :designer, cents: (accepted["total_htva"].to_f * 100).round,
                 version: accepted["label"].presence || "V#{accepted["number"]}",
                 accepted_on: (Date.parse(accepted["accepted_at"].to_s) rescue nil),
                 url: offer["url"].presence || tool.url,
                 hours_min: accepted["hours_min"]&.to_f, hours_max: accepted["hours_max"]&.to_f)
    end
  end
end
