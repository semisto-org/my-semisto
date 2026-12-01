module Adminland
  # ISC-105→116 — Nova token-consumption & cost view. Admin-only (BaseController),
  # strictly scoped to the current hub (ISC-114/115). Read-only analytics over
  # NovaUsageEvent: totals, per-project, per-ping, per-model, per-user, daily trend.
  class NovaUsageController < BaseController
    def index
      @end_date   = parse_date(params[:end_date]) || Date.current
      @start_date = parse_date(params[:start_date]) || (@end_date - 29.days)
      @start_date, @end_date = @end_date, @start_date if @start_date > @end_date
      @eur_per_usd = NovaPricing.eur_per_usd

      # Hub isolation (ISC-114): every row comes through in_hub(current_hub).
      @rows = NovaUsageEvent.in_hub(current_hub)
                            .where(created_at: @start_date.beginning_of_day..@end_date.end_of_day)
                            .includes(:project, :ping_conversation, :user)
                            .order(created_at: :desc)
                            .to_a

      @total      = summarize(@rows)
      @by_project = grouped(@rows.select(&:project_id), &:project)
      @by_ping    = grouped(@rows.select(&:ping_conversation_id), &:ping_conversation)
      @by_model   = grouped(@rows, &:model)
      # #1327 (ISC-1399) — PAR TÂCHE, et pas seulement par modèle. Depuis que
      # plusieurs travaux partagent le même modèle (rédaction, relais, et
      # maintenant la détection d'espèces sur photo), le tableau « par modèle »
      # ne dit plus laquelle a coûté : une facture qui triple y apparaît comme
      # une seule ligne qui triple. La tâche, elle, nomme le POURQUOI.
      @by_task    = grouped(@rows.select { |r| r.task.present? }, &:task)
      @by_user    = grouped(@rows.select(&:user_id), &:user)
      @by_day     = (@start_date..@end_date).map { |d| [ d, summarize(@rows.select { |r| r.created_at.to_date == d }) ] }
      @peak_day   = @by_day.map { |_, s| s[:total_tokens] }.max.to_i
    end

    private

    def parse_date(value)
      Date.parse(value) if value.present?
    rescue ArgumentError
      nil
    end

    # Aggregate a set of events into a totals hash (tokens split + cost + count).
    def summarize(rows)
      {
        count:          rows.size,
        input:          rows.sum(&:input_tokens),
        output:         rows.sum(&:output_tokens),
        cache_creation: rows.sum(&:cache_creation_input_tokens),
        cache_read:     rows.sum(&:cache_read_input_tokens),
        total_tokens:   rows.sum(&:total_tokens),
        # ISC-624 — les recherches web se comptent en REQUÊTES, pas en tokens :
        # elles vivent donc à côté du total de tokens, jamais dedans.
        web_search:     rows.sum(&:web_search_requests),
        cost_usd:       rows.sum(&:cost_usd),
        cost_eur:       rows.sum(&:cost_eur)
      }
    end

    # Group rows by a key (block) and summarize each group, sorted by cost desc.
    def grouped(rows, &key)
      rows.group_by(&key)
          .map { |k, group| [ k, summarize(group) ] }
          .sort_by { |_, s| -s[:cost_eur] }
    end
  end
end
