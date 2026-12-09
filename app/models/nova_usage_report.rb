# La consommation de Nova d'un hub sur une plage de dates : le jumeau, pour
# l'écran React (`/app/hub/settings/nova-usage`), de l'ancien
# `Adminland::NovaUsageController#index` (ISC-105→116). Lecture seule sur
# `NovaUsageEvent`, TOUJOURS bornée au hub donné (ISC-114) : aucune ligne d'un
# autre hub n'entre dans le calcul.
#
# Les montants sortent en euros (taux `NovaPricing.eur_per_usd`), les tokens en
# entiers. La plage est plafonnée à `MAX_JOURS` : la tendance rend un point par
# jour, une plage de dix ans ne doit pas pouvoir l'allonger sans fin.
class NovaUsageReport
  MAX_JOURS = 366
  DEFAUT_JOURS = 30

  attr_reader :hub, :start_date, :end_date

  def initialize(hub:, start_date: nil, end_date: nil)
    @hub = hub
    fin = parse(end_date) || Date.current
    debut = parse(start_date) || (fin - (DEFAUT_JOURS - 1).days)
    debut, fin = fin, debut if debut > fin
    @end_date = fin
    @start_date = [ debut, fin - (MAX_JOURS - 1).days ].max
  end

  def as_json(*)
    par_jour = (start_date..end_date).map { |d| [ d, resume(rows_by_day[d] || []) ] }
    {
      start_date: start_date.iso8601,
      end_date: end_date.iso8601,
      eur_per_usd: NovaPricing.eur_per_usd,
      total: resume(rows),
      by_day: par_jour.map { |d, s| s.merge(date: d.iso8601) },
      peak_tokens: par_jour.map { |_, s| s[:total_tokens] }.max.to_i,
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

  def resume(lignes)
    {
      count: lignes.size,
      input: lignes.sum(&:input_tokens),
      output: lignes.sum(&:output_tokens),
      cache_creation: lignes.sum(&:cache_creation_input_tokens),
      cache_read: lignes.sum(&:cache_read_input_tokens),
      total_tokens: lignes.sum(&:total_tokens),
      # ISC-624 : les recherches web se comptent en requêtes, à côté des tokens.
      web_search: lignes.sum(&:web_search_requests),
      cost_eur: lignes.sum(&:cost_eur).round(4)
    }
  end

  # Une ligne par clé, la plus chère d'abord ; `libelle` donne le nom depuis
  # n'importe laquelle des lignes du groupe. Un nom introuvable reste nil (le
  # client écrit « (inconnu) »).
  def groupe(lignes, cle, libelle)
    lignes.group_by(&cle)
          .map { |k, l| resume(l).merge(key: k, label: libelle.call(l.first)) }
          .sort_by { |s| -s[:cost_eur] }
  end
end
