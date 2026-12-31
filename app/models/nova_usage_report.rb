# La consommation de Nova d'un hub sur une plage de dates : le jumeau, pour
# l'écran React (`/app/hub/settings/nova-usage`), de l'ancien
# `Adminland::NovaUsageController#index` (ISC-105→116). Lecture seule sur
# `NovaUsageEvent`, TOUJOURS bornée au hub donné (ISC-114) : aucune ligne d'un
# autre hub n'entre dans le calcul.
#
# Les montants sortent en euros (taux `NovaPricing.eur_per_usd`), les tokens en
# entiers. La plage est plafonnée à `MAX_DAYS` : la tendance rend un point par
# jour, une plage de dix ans ne doit pas pouvoir l'allonger sans fin.
class NovaUsageReport
  MAX_DAYS = 366
  DEFAULT_DAYS_BACK = 30

  attr_reader :hub, :start_date, :end_date

  def initialize(hub:, start_date: nil, end_date: nil)
    @hub = hub
    finish = parse(end_date) || Date.current
    start = parse(start_date) || (finish - (DEFAULT_DAYS_BACK - 1).days)
    start, finish = finish, start if start > finish
    @end_date = finish
    @start_date = [ start, finish - (MAX_DAYS - 1).days ].max
  end

  def as_json(*)
    by_day = (start_date..end_date).map { |d| [ d, resume(rows_by_day[d] || []) ] }
    {
      start_date: start_date.iso8601,
      end_date: end_date.iso8601,
      eur_per_usd: NovaPricing.eur_per_usd,
      total: resume(rows),
      by_day: by_day.map { |d, s| s.merge(date: d.iso8601) },
      peak_tokens: by_day.map { |_, s| s[:total_tokens] }.max.to_i,
      by_project: groupe(rows.select(&:project_id), :project_id, ->(r) { r.project&.name }),
      by_ping: groupe(rows.select(&:ping_conversation_id), :ping_conversation_id,
                         ->(r) { r.ping_conversation&.name.presence || "Conversation ##{r.ping_conversation_id}" }),
      by_model: groupe(rows, :model, ->(r) { r.model }),
      by_task: groupe(rows.select { |r| r.task.present? }, :task, ->(r) { I18n.t("ui.nova_usage_taches.#{r.task}", default: r.task.to_s) }),
      by_user: groupe(rows.select(&:user_id), :user_id, ->(r) { r.user&.display_name })
    }
  end

  private

  def rows
    @rows ||= NovaUsageEvent.in_hub(hub)
                            .where(created_at: start_date.beginning_of_day..end_date.end_of_day)
                            .includes(:project, :ping_conversation, :user)
                            .order(created_at: :desc)
                            .to_a
  end

  def rows_by_day = @rows_by_day ||= rows.group_by { |r| r.created_at.to_date }

  def parse(value)
    Date.parse(value.to_s) if value.present?
  rescue ArgumentError
    nil
  end

  def resume(rows)
    {
      count: rows.size,
      input: rows.sum(&:input_tokens),
      output: rows.sum(&:output_tokens),
      cache_creation: rows.sum(&:cache_creation_input_tokens),
      cache_read: rows.sum(&:cache_read_input_tokens),
      total_tokens: rows.sum(&:total_tokens),
      # ISC-624 : les recherches web se comptent en requêtes, à côté des tokens.
      web_search: rows.sum(&:web_search_requests),
      cost_eur: rows.sum(&:cost_eur).round(4)
    }
  end

  # Une ligne par clé, la plus chère d'abord ; `libelle` donne le nom depuis
  # n'importe laquelle des lignes du groupe. Un nom introuvable reste nil (le
  # client écrit « (inconnu) »).
  def groupe(rows, key, label)
    rows.group_by(&key)
          .map { |k, l| resume(l).merge(key: k, label: label.call(l.first)) }
          .sort_by { |s| -s[:cost_eur] }
  end
end
