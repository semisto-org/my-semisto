# v2 (C9) : la section « Données » des Réglages du hub en React
# (`/app/hub/reglages/exports`, `/trash`, `/emails`), les jumeaux des écrans
# v1 `HubSettings::ExportsController`, `TrashController` et
# `EmailDeliveriesController`.
#
# Tout est lu DANS le hub donné, par les mêmes portées que la v1 :
# `hub.hub_exports`, `Recording.visible_to` + `hub.projects.trashed`,
# `EmailDelivery.for_hub`. Le contrôleur ne l'appelle qu'après la garde admin.
#
# Données personnelles : ce qui sort ici ne va qu'aux admins du hub. L'erreur
# brute d'un export échoué n'est pas rendue (elle peut citer un titre ou un
# nom de fichier) : l'écran dit seulement que l'export a échoué.
class HubDataView
  TRASH_LIMIT = ::HubSettings::TrashController::PER_PAGE
  EXPORTS_LIMIT = 20

  attr_reader :hub, :reader

  def initialize(hub:, reader:)
    @hub = hub
    @reader = reader
  end

  def frame = HubReglagesVue.new(hub: hub, lecteur: reader).cadre

  # ── Exports ─────────────────────────────────────────────────────────────────

  def exports
    list = hub.hub_exports.recent.includes(:requester, archive_attachment: :blob).limit(EXPORTS_LIMIT).to_a
    {
      exports: list.map { |e| export(e) },
      running: hub.hub_exports.where(status: %w[pending running]).exists?,
      retention_days: HubExport::RETENTION.in_days.to_i
    }
  end

  def export(e)
    {
      id: e.id,
      status: e.status,
      label: I18n.t("ui.exports_status_#{e.status}"),
      created_at: e.created_at.iso8601,
      requested_by: e.requester&.display_name,
      recordings: e.ready? ? e.recordings_count : nil,
      files: e.ready? ? e.attachments_count : nil,
      expires_at: e.expires_at&.iso8601,
      expired: e.ready? && e.expired?,
      downloadable: e.downloadable?
    }
  end

  # ── Corbeille ───────────────────────────────────────────────────────────────

  def trash
    items = Recording.visible_to(reader, hub).where(status: "trashed")
                     .preload(:bucket, :creator, :recordable)
                     .order(trashed_at: :desc, id: :desc).limit(TRASH_LIMIT).to_a
    projects = hub.projects.trashed.order(trashed_at: :desc, id: :desc).limit(TRASH_LIMIT).to_a
    {
      projects: projects.map do |p|
        { id: p.id, name: p.name, trashed_at: p.trashed_at&.iso8601, kept: !p.purgeable? }
      end,
      items: items.map { |r| item(r) },
      truncated: items.size >= TRASH_LIMIT,
      limit: TRASH_LIMIT
    }
  end

  # ── Journal des e-mails ─────────────────────────────────────────────────────

  def emails(query:, status:, sign_in:, page:)
    scope = EmailDelivery.for_hub(hub).search(query)
    scope = scope.where(status: status) if status
    scope = scope.sign_in if sign_in
    rows = scope.recent_first.offset((page - 1) * EmailDelivery::PER_PAGE).limit(EmailDelivery::PER_PAGE + 1).to_a
    {
      filters: { q: query.to_s, status: status, sign_in: sign_in },
      statuses: EmailDelivery::STATUSES.map { |s| { key: s, label: I18n.t("email_deliveries.statuses.#{s}") } },
      retention_days: EmailDelivery::RETENTION.in_days.to_i,
      page: page,
      more: rows.size > EmailDelivery::PER_PAGE,
      emails: rows.first(EmailDelivery::PER_PAGE).map { |d| email(d) }
    }
  end

  private

  def item(r)
    contact = r.recordable.is_a?(Contact) && !r.recordable.purgeable? ? r.recordable : nil
    {
      id: r.id,
      title: r.title.presence || type_label(r),
      type: type_label(r),
      project: r.bucket && { id: r.bucket.id, name: r.bucket.name },
      trashed_at: r.trashed_at&.iso8601,
      # #1381 : un contact inscrit à une formation, la purge ne le prendra pas.
      kept: contact ? I18n.t("ui.hub_trash_contact_kept", count: contact.participants.count) : nil
    }
  end

  def type_label(r) = I18n.t("search.types.#{r.recordable_type.to_s.underscore}", default: r.recordable_type.to_s.titleize)

  def email(d)
    {
      id: d.id,
      sent_at: d.created_at.iso8601,
      recipient: d.recipient,
      kind: without_em_dash(d.kind_label),
      sign_in: d.sign_in?,
      status: d.status,
      status_label: I18n.t("email_deliveries.statuses.#{d.status}"),
      reason: d.reason.present? ? without_em_dash(I18n.t("email_deliveries.reasons.#{d.reason}", default: d.reason)) : nil,
      error: d.status == "failed" ? d.error_message : nil
    }
  end

  # Les libellés partagés avec la v1 portent des tirets cadratins ; la v2 n'en
  # affiche pas.
  def without_em_dash(text) = text.to_s.gsub(/\s*\u2014\s*/, " : ")
end
