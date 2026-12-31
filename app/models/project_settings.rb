# v2 : « Réglages du projet » (`projects#edit` et les bascules du menu ··· de
# `projects/_settings_menu` en v1), pour l'app React.
#
# Le projet se résout comme son accueil (`ProjectHome.trouver` : l'un de
# mes hubs, `Project.openable_by`, ni gabarit ni Builder). L'écran entier est
# un réglage : la garde est `Project#manageable_by?` (admin du hub ou « Admin
# du projet »), lue par le contrôleur avant de rendre quoi que ce soit.
#
# - le nom et la description (le HTML source que l'éditeur reprend, fichiers
#   joints compris, et les vidéos ou cadres intégrés gardés intacts en jetons
#   (`PreservedBlocks`) ; une description que l'éditeur ne sait pas relire, une image
#   d'adresse relative par exemple, ne s'édite pas ici : elle se lit, assainie) ;
# - l'accès (`invite_only` / `all_access`) ;
# - les outils : les onglets de la v1 (`Project#settings_tools`), chacun
#   affiché ou masqué ;
# - l'image du projet, les réglages propres à chaque outil ;
# - les dates, la veille de Nova, le pôle ; l'ajout d'un outil (messages,
#   tâches, documents, lien externe), le nom, l'ordre et le retrait d'un lien ;
# - archiver, désarchiver (jamais le QG) et jeter (admin du hub seulement,
#   jamais le QG), avec le délai de la corbeille.
class ProjectSettings
  attr_reader :user, :project, :hub

  def initialize(user, project)
    @user = user
    @project = project
    @hub = project.hub
  end

  def as_json(*)
    {
      project: {
        id: project.id, name: project.name, hub_id: project.hub_id,
        kind: I18n.t("enums.project_kind.#{project.kind}", default: project.kind),
        access: project.access,
        hq: project.hq?,
        archived: project.status == "archived",
        description_editable: description_editable?,
        description_html: description_html,
        description_source_html: (html_source_with_attachments(project.description) if description_editable?),
        starts_on: project.starts_on&.iso8601,
        ends_on: project.ends_on&.iso8601,
        nova_watch: project.nova_watch,
        pole_id: project.pole_id,
        folder_id: project.folder_id,
        image_url: image_url
      },
      folders: hub.folders.ordered.map { |f| { id: f.id, name: f.name } },
      poles: hub.poles.where(enabled: true).order(:position).map { |po| { id: po.id, label: po.label } },
      tools: tools,
      tools_outside_tabs: tools_outside_tabs,
      addable: addable(tools),
      can_archive: !project.hq?,
      can_trash: hub_admin? && !project.hq?,
      trash_days: TrashPurgeJob::RETENTION.in_days.to_i
    }
  end

  # Les outils qui ont leurs réglages d'instance sans être un onglet (`Tool::OFF_DOCK_KINDS`,
  # `Tool::OFF_TAB_KINDS`) : le Chat et le Calendrier.
  OUTSIDE_TABS = (Tool::OFF_DOCK_KINDS + Tool::OFF_TAB_KINDS).freeze

  # L'écran React « Réglages de l'outil » sait-il montrer cet outil ? Un onglet du
  # projet, ou le Chat et le Calendrier. Sinon la page v1 de `tools#edit` reste servie.
  def self.rule_in_react?(project, tool, hub)
    OUTSIDE_TABS.include?(tool.kind) || project.settings_tools(hub).exists?(id: tool.id)
  end

  # Les outils qui s'ajoutent depuis l'écran : ceux que la v1 propose dans
  # « Ajouter un outil » (messages, tâches, documents, tableau de cartes,
  # reporting, rétrospective, carte du Designer, lien externe), filtrés par
  # `dock_installable_kinds` (hub, projet de design). La carte du Designer et le
  # lien externe demandent une adresse (`Tool::URL_KINDS`).
  ADDABLE_TOOLS = %w[message_board todoset vault card_table reporting retrospective designer_map external_link].freeze

  private

  def tools
    @tools ||= project.settings_tools(hub).map { |t| tool_json(t) }
  end

  # Le Chat (ses salons) et le Calendrier : hors des onglets, donc hors de la
  # liste ci-dessus, mais leurs réglages (`tools#edit` en v1 : nom, case propre
  # au type, retrait d'une instance vide) sont ceux de n'importe quel outil.
  def tools_outside_tabs
    @tools_outside_tabs ||= project.tools.where(kind: OUTSIDE_TABS).ordered.map { |t| tool_json(t) }
  end

  def tool_json(t)
    { id: t.id, kind: t.kind, name: t.display_name, enabled: t.enabled,
      custom_name: t.name.to_s, default_name: t.default_name,
      url: (t.url if t.url_kind?), removable: t.removable?,
      # Les réglages propres à l'instance (`tools#edit` en v1, #808 / #825) :
      # l'adresse et le libellé d'un lien externe ou d'une carte du Designer,
      # la phrase d'un lien externe, et les cases que le modèle déclare pour ce
      # type (`Tool::SETTING_DEFAULTS`) avec leurs libellés.
      url_kind: t.url_kind?,
      description: (t.description.to_s if t.kind == "external_link"),
      settings: t.setting_keys.map do |key|
        { key: key, active: t.setting(key) != false,
          label: I18n.t("tool_settings.#{key}.label"), help: I18n.t("tool_settings.#{key}.hint") }
      end }
  end

  # L'image du projet (`projects#edit` en v1, ISC-596) : la variante carrée que
  # sert la pastille, ou nil (la pastille d'initiale colorée par pôle reste le défaut).
  def image_url
    return nil unless project.icon.attached?

    paths = Rails.application.routes.url_helpers
    project.icon.variable? ? paths.rails_representation_path(project.icon_variant, only_path: true) : paths.rails_blob_path(project.icon, only_path: true)
  end

  # Un outil unique ne s'ajoute qu'une fois ; les liens externes et les cartes
  # du Designer (`Tool::URL_KINDS`), à volonté.
  def addable(set)
    allowed = project.dock_installable_kinds(hub) & ADDABLE_TOOLS
    allowed.reject { |k| Tool::URL_KINDS.exclude?(k) && set.any? { |o| o[:kind] == k } }
          .map { |k| { kind: k, label: I18n.t("ui.tool_#{k}", default: k.titleize), url_required: Tool::URL_KINDS.include?(k) } }
  end

  # La description passe par l'éditeur de l'écran seulement s'il sait la
  # relire, fichiers joints et blocs gardés compris (`RichEditor`) ; sinon
  # elle reste en lecture seule.
  def description_editable? = RichEditor.readable_back_with_attachments?(project.description)

  def html_source_with_attachments(rich_text) = RichBodyWithAttachments.source_html(rich_text)

  def description_html = ActionController::Base.helpers.sanitize(project.description&.body&.to_html.to_s)

  def hub_admin? = Membership.exists?(user_id: user.id, hub_id: hub.id, role: "admin")
end
