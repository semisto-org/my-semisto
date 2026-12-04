# v2 : « Réglages du projet » (`projects#edit` et les bascules du menu ··· de
# `projects/_settings_menu` en v1), pour l'app React.
#
# Le projet se résout comme son accueil (`AccueilDuProjet.trouver` : l'un de
# mes hubs, `Project.openable_by`, ni gabarit ni Builder). L'écran entier est
# un réglage : la garde est `Project#manageable_by?` (admin du hub ou « Admin
# du projet »), lue par le contrôleur avant de rendre quoi que ce soit.
#
# - le nom et la description (le HTML source que l'éditeur reprend ; une
#   description qui porte des pièces jointes ne s'édite pas ici, comme un
#   message) ;
# - l'accès (`invite_only` / `all_access`) ;
# - les outils : les onglets de la v1 (`Project#settings_tools`), chacun
#   affiché ou masqué ;
# - archiver, désarchiver (jamais le QG) et jeter (admin du hub seulement,
#   jamais le QG), avec le délai de la corbeille.
class ReglagesDuProjet
  attr_reader :user, :projet, :hub

  def initialize(user, projet)
    @user = user
    @projet = projet
    @hub = projet.hub
  end

  def as_json(*)
    {
      projet: {
        id: projet.id, name: projet.name, hub_id: projet.hub_id,
        kind: I18n.t("enums.project_kind.#{projet.kind}", default: projet.kind),
        access: projet.access,
        hq: projet.hq?,
        archived: projet.status == "archived",
        description_editable: description_editable?,
        description_html: (description_html if description_editable?)
      },
      outils: projet.settings_tools(hub).map { |t| { id: t.id, kind: t.kind, name: t.display_name, enabled: t.enabled } },
      peut_archiver: !(projet.hq? || projet.builder?),
      peut_jeter: admin_du_hub? && !(projet.hq? || projet.builder?),
      corbeille_jours: TrashPurgeJob::RETENTION.in_days.to_i
    }
  end

  private

  # La description passe par l'éditeur de l'écran seulement s'il sait la
  # relire (`EditeurRiche`) ; sinon elle se modifie dans l'ancienne version.
  def description_editable? = EditeurRiche.relisible?(projet.description)

  def description_html = ActionController::Base.helpers.sanitize(projet.description&.body&.to_html.to_s)

  def admin_du_hub? = Membership.exists?(user_id: user.id, hub_id: hub.id, role: "admin")
end
