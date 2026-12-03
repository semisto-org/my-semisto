# v2 : ce que l'écran « Nouveau projet » propose (`projects#new` et la section
# « Créer depuis un template » de `projects#index` en v1), dans le hub courant.
#
# - les types du formulaire (`Project::FORM_KINDS`, sans « Formation » qui naît
#   depuis Academy), avec le libellé de l'écran ;
# - les types qui naissent avec des timesheets cochées (un design, #1284) ;
# - les outils du picker (`Project.pickable_tools(hub)`, moins ce que le hub a
#   éteint), pré-cochés, et ceux qui s'installent toujours sans se choisir
#   (`Tool::OFF_TAB_KINDS`, le calendrier) ;
# - les modèles actifs du hub, ceux que tout membre peut instancier en v1.
class NouveauProjet
  def initialize(user, hub)
    @user = user
    @hub = hub
  end

  def as_json(*)
    outils = Project.pickable_tools(@hub)
    {
      hub: { id: @hub.id, name: @hub.name },
      plusieurs_hubs: @user.hubs.count > 1,
      types: Project::FORM_KINDS.map { |k| { value: k, label: I18n.t("enums.project_kind.#{k}", default: k.humanize) } },
      type_par_defaut: "circle",
      types_avec_timesheets: %w[design],
      outils: outils.except(*Tool::OFF_TAB_KINDS).map { |kind, nom| { kind: kind, label: I18n.t("ui.tool_#{kind}", default: nom) } },
      outils_toujours: outils.keys & Tool::OFF_TAB_KINDS,
      modeles: @hub.projects.active.where(is_template: true).order(:name).map { |m| { id: m.id, name: m.name } }
    }
  end
end
