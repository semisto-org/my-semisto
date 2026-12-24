# v2 : la corbeille et les éléments archivés d'UN projet (`projects#trash` et
# `projects#archived` en v1), pour l'app React.
#
# Aucune règle d'accès n'est réécrite ici, ce sont celles de la v1 :
#   · le projet se résout comme son accueil (`AccueilDuProjet.trouver`), puis la
#     porte de ces deux écrans est celle de l'appartenance
#     (`ProjectsController#visible?`) : projet ouvert à tout le hub, membre du
#     projet, ou admin du hub. Un projet à la corbeille n'a pas d'écran ;
#   · restaurer passe par `POST /recordings/:id/restore`, la porte de l'API qui
#     applique les droits d'écriture du projet ;
#   · la v1 n'a PAS de suppression définitive à ce niveau : la purge est le
#     travail de `TrashPurgeJob`, après `TrashPurgeJob::RETENTION`. Ni « vider »
#     ni « supprimer pour de bon » ici.
class CorbeilleDuProjet
  # Une borne, comme la corbeille du hub (`HubDataView::TRASH_LIMIT`).
  LIMITE = 500

  attr_reader :user, :projet

  def self.trouver(user, id)
    projet = AccueilDuProjet.trouver(user, id)
    return nil unless projet && !projet.trashed?

    hub_admin = Membership.exists?(user_id: user.id, hub_id: projet.hub_id, role: "admin")
    ouvert = projet.access == "all_access" || projet.members.include?(user) || hub_admin
    ouvert ? new(user, projet) : nil
  end

  def initialize(user, projet)
    @user = user
    @projet = projet
  end

  def projet_json
    { id: projet.id, name: projet.name, hub_id: projet.hub_id }
  end

  def corbeille
    lignes = projet.recordings.where(status: "trashed").preload(:recordable, :parent)
                   .order(trashed_at: :desc, id: :desc).limit(LIMITE + 1).to_a
    {
      projet: projet_json,
      retention_jours: TrashPurgeJob::RETENTION.in_days.to_i,
      tronque: lignes.size > LIMITE,
      elements: lignes.first(LIMITE).map do |r|
        { id: r.id, title: titre_jete(r), kind: genre_jete(r), trashed_at: r.trashed_at&.iso8601,
          kept: r.purge_kept_reason }
      end
    }
  end

  def archives
    lignes = projet.recordings.where(status: "archived").preload(:recordable, :parent)
                   .order(archived_at: :desc, id: :asc).limit(LIMITE + 1).to_a
    {
      projet: projet_json,
      tronque: lignes.size > LIMITE,
      elements: lignes.first(LIMITE).map do |r|
        # Un élément parti EN BLOC avec son parent (une carte avec sa colonne) est
        # rendu avec lui : seul le parent porte « Restaurer » (ISC-363).
        avec_parent = r.parent && r.parent.status == "archived" && r.parent.archived_at == r.archived_at
        {
          id: r.id,
          title: r.title.presence || r.recordable_type,
          kind: genre(r),
          archived_at: r.archived_at&.iso8601,
          avec_parent: avec_parent ? (r.parent.title.presence || r.parent.recordable_type) : nil
        }
      end
    }
  end

  private

  def genre(recording)
    I18n.t("activerecord.models.#{recording.recordable_type.underscore}", default: recording.recordable_type)
  end

  # Un commentaire jeté se nomme par son extrait (`ApplicationHelper#trashed_recording_title`).
  def titre_jete(recording)
    return recording.title.presence || recording.recordable_type unless recording.recordable_type == "Comment"

    extrait = recording.recordable.body.to_plain_text.squish.truncate(ApplicationHelper::COMMENT_EXCERPT)
    extrait.presence || I18n.t("ui.corbeille_commentaire")
  end

  def genre_jete(recording)
    return genre(recording) unless recording.recordable_type == "Comment"

    porteur = recording.parent&.title.presence
    porteur ? I18n.t("ui.corbeille_commentaire_sur", porteur: porteur) : I18n.t("ui.corbeille_commentaire")
  end
end
