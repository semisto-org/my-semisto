# v2 : la corbeille et les éléments archivés d'UN projet (`projects#trash` et
# `projects#archived` en v1), pour l'app React.
#
# Aucune règle d'accès n'est réécrite ici, ce sont celles de la v1 :
#   · le projet se résout comme son accueil (`ProjectHome.trouver`), puis la
#     porte de ces deux écrans est celle de l'appartenance
#     (`ProjectsController#visible?`) : projet ouvert à tout le hub, membre du
#     projet, ou admin du hub. Un projet à la corbeille n'a pas d'écran ;
#   · restaurer passe par `POST /recordings/:id/restore`, la porte de l'API qui
#     applique les droits d'écriture du projet ;
#   · la v1 n'a PAS de suppression définitive à ce niveau : la purge est le
#     travail de `TrashPurgeJob`, après `TrashPurgeJob::RETENTION`. Ni « vider »
#     ni « supprimer pour de bon » ici.
class ProjectTrash
  # Une borne, comme la corbeille du hub (`HubDataView::TRASH_LIMIT`).
  LIMIT = 500

  attr_reader :user, :project

  def self.find(user, id)
    project = ProjectHome.find(user, id)
    return nil unless project && !project.trashed?

    hub_admin = Membership.exists?(user_id: user.id, hub_id: project.hub_id, role: "admin")
    open = project.access == "all_access" || project.members.include?(user) || hub_admin
    open ? new(user, project) : nil
  end

  def initialize(user, project)
    @user = user
    @project = project
  end

  def project_json
    { id: project.id, name: project.name, hub_id: project.hub_id }
  end

  def trash
    rows = project.recordings.where(status: "trashed").preload(:recordable, :parent)
                   .order(trashed_at: :desc, id: :desc).limit(LIMIT + 1).to_a
    {
      project: project_json,
      retention_days: TrashPurgeJob::RETENTION.in_days.to_i,
      truncated: rows.size > LIMIT,
      elements: rows.first(LIMIT).map do |r|
        { id: r.id, title: discarded_title(r), kind: discarded_kind(r), trashed_at: r.trashed_at&.iso8601,
          kept: r.purge_kept_reason }
      end
    }
  end

  def archives
    rows = project.recordings.where(status: "archived").preload(:recordable, :parent)
                   .order(archived_at: :desc, id: :asc).limit(LIMIT + 1).to_a
    {
      project: project_json,
      truncated: rows.size > LIMIT,
      elements: rows.first(LIMIT).map do |r|
        # Un élément parti EN BLOC avec son parent (une carte avec sa colonne) est
        # rendu avec lui : seul le parent porte « Restaurer » (ISC-363).
        with_parent = r.parent && r.parent.status == "archived" && r.parent.archived_at == r.archived_at
        {
          id: r.id,
          title: r.title.presence || r.recordable_type,
          kind: kind(r),
          archived_at: r.archived_at&.iso8601,
          with_parent: with_parent ? (r.parent.title.presence || r.parent.recordable_type) : nil
        }
      end
    }
  end

  private

  def kind(recording)
    I18n.t("activerecord.models.#{recording.recordable_type.underscore}", default: recording.recordable_type)
  end

  # Un commentaire jeté se nomme par son extrait (`ApplicationHelper#trashed_recording_title`).
  def discarded_title(recording)
    return recording.title.presence || recording.recordable_type unless recording.recordable_type == "Comment"

    excerpt = recording.recordable.body.to_plain_text.squish.truncate(ApplicationHelper::COMMENT_EXCERPT)
    excerpt.presence || I18n.t("ui.corbeille_commentaire")
  end

  def discarded_kind(recording)
    return kind(recording) unless recording.recordable_type == "Comment"

    bearer = recording.parent&.title.presence
    bearer ? I18n.t("ui.corbeille_commentaire_sur", holder: bearer) : I18n.t("ui.corbeille_commentaire")
  end
end
