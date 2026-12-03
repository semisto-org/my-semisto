# v2 (C9) : la section « Données » des Réglages du hub en React
# (`/app/hub/reglages/exports`, `/corbeille`, `/emails`), les jumeaux des écrans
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
class HubDonneesVue
  CORBEILLE_MAX = ::HubSettings::TrashController::PER_PAGE
  EXPORTS_MAX = 20

  attr_reader :hub, :lecteur

  def initialize(hub:, lecteur:)
    @hub = hub
    @lecteur = lecteur
  end

  def cadre = HubReglagesVue.new(hub: hub, lecteur: lecteur).cadre

  # ── Exports ─────────────────────────────────────────────────────────────────

  def exports
    liste = hub.hub_exports.recent.includes(:requester, archive_attachment: :blob).limit(EXPORTS_MAX).to_a
    {
      exports: liste.map { |e| export(e) },
      en_cours: liste.any?(&:running?) || hub.hub_exports.where(status: %w[pending running]).exists?,
      retention_jours: HubExport::RETENTION.in_days.to_i
    }
  end

  def export(e)
    {
      id: e.id,
      statut: e.status,
      libelle: I18n.t("ui.exports_status_#{e.status}"),
      cree_le: e.created_at.iso8601,
      par: e.requester&.display_name,
      elements: e.ready? ? e.recordings_count : nil,
      fichiers: e.ready? ? e.attachments_count : nil,
      expire_le: e.expires_at&.iso8601,
      expire: e.ready? && e.expired?,
      telechargeable: e.downloadable?
    }
  end

  # ── Corbeille ───────────────────────────────────────────────────────────────

  def corbeille
    elements = Recording.visible_to(lecteur, hub).where(status: "trashed")
                        .preload(:bucket, :creator, :recordable)
                        .order(trashed_at: :desc, id: :desc).limit(CORBEILLE_MAX).to_a
    projets = hub.projects.trashed.order(trashed_at: :desc, id: :desc).limit(CORBEILLE_MAX).to_a
    {
      projets: projets.map do |p|
        { id: p.id, nom: p.name, corbeille_le: p.trashed_at&.iso8601, garde: !p.purgeable? }
      end,
      elements: elements.map { |r| element(r) },
      tronque: elements.size >= CORBEILLE_MAX,
      max: CORBEILLE_MAX
    }
  end

  # ── Journal des e-mails ─────────────────────────────────────────────────────

  def emails(q:, statut:, connexion:, page:)
    scope = EmailDelivery.for_hub(hub).search(q)
    scope = scope.where(status: statut) if statut
    scope = scope.sign_in if connexion
    lignes = scope.recent_first.offset((page - 1) * EmailDelivery::PER_PAGE).limit(EmailDelivery::PER_PAGE + 1).to_a
    {
      filtres: { q: q.to_s, statut: statut, connexion: connexion },
      statuts: EmailDelivery::STATUSES.map { |s| { cle: s, libelle: I18n.t("email_deliveries.statuses.#{s}") } },
      retention_jours: EmailDelivery::RETENTION.in_days.to_i,
      page: page,
      plus: lignes.size > EmailDelivery::PER_PAGE,
      emails: lignes.first(EmailDelivery::PER_PAGE).map { |d| email(d) }
    }
  end

  private

  def element(r)
    contact = r.recordable.is_a?(Contact) && !r.recordable.purgeable? ? r.recordable : nil
    {
      id: r.id,
      titre: r.title.presence || type_de(r),
      type: type_de(r),
      projet: r.bucket && { id: r.bucket.id, nom: r.bucket.name },
      corbeille_le: r.trashed_at&.iso8601,
      # #1381 : un contact inscrit à une formation, la purge ne le prendra pas.
      garde: contact ? I18n.t("ui.hub_trash_contact_kept", count: contact.participants.count) : nil
    }
  end

  def type_de(r) = I18n.t("search.types.#{r.recordable_type.to_s.underscore}", default: r.recordable_type.to_s.titleize)

  def email(d)
    {
      id: d.id,
      le: d.created_at.iso8601,
      destinataire: d.recipient,
      type: sans_cadratin(d.kind_label),
      connexion: d.sign_in?,
      statut: d.status,
      libelle_statut: I18n.t("email_deliveries.statuses.#{d.status}"),
      raison: d.reason.present? ? sans_cadratin(I18n.t("email_deliveries.reasons.#{d.reason}", default: d.reason)) : nil,
      erreur: d.status == "failed" ? d.error_message : nil
    }
  end

  # Les libellés partagés avec la v1 portent des tirets cadratins ; la v2 n'en
  # affiche pas.
  def sans_cadratin(texte) = texte.to_s.gsub(/\s*—\s*/, " : ")
end
