# v2 (C5) : ce que lisent les Réglages du hub en React (`/app/hub/settings/people/…`),
# les jumeaux des écrans v1 `HubSettings::PeopleController#index` et
# `HubSettings::GroupsController#index`.
#
# Tout est lu DANS le hub donné : les personnes par ses adhésions, les groupes
# par `hub.groups`, les projets par `hub.projects`. Le contrôleur ne l'appelle
# qu'après la garde admin.
class HubReglagesVue
  CHEMINS = Rails.application.routes.url_helpers

  attr_reader :hub, :lecteur

  def initialize(hub:, lecteur:)
    @hub = hub
    @lecteur = lecteur
  end

  # La navigation de réglages à gauche (maquette HubReglages), par groupes. Tous
  # les écrans sont refaits : chaque entrée est une adresse `/app/…`.
  def cadre
    {
      hub: { id: hub.id, nom: hub.name },
      navigation: [
        groupe("hub", [
          entree("general", "/app/hub/settings"),
          entree("language", "/app/hub/settings/language"),
          entree("finances", "/app/hub/settings/finances"),
          entree("taxes", "/app/hub/settings/taxes"),
          entree("finance_categories", url_categories_financieres),
          entree("poles", "/app/hub/settings/poles"),
          entree("outils", "/app/hub/settings/tools"),
          entree("categories_messages", "/app/hub/settings/message-categories"),
          entree("types_reunion", "/app/hub/settings/meeting-types"),
          entree("projets", "/app/hub/settings/projects"),
          entree("modeles", "/app/hub/settings/templates"),
          entree("modeles_listes", "/app/hub/settings/list-templates"),
          entree("conges", "/app/school-holidays")
        ]),
        groupe("personnes", [
          entree("personnes", "/app/hub/settings/people"),
          entree("groupes", "/app/hub/settings/groups"),
          entree("welcome_screen", "/app/hub/settings/welcome-screen"),
          entree("reaffecter", "/app/hub/settings/reassign")
        ]),
        groupe("semos", [
          entree("debouches", "/app/hub/settings/semos-outlets"),
          entree("marketplace", "/app/hub/settings/marketplace")
        ]),
        groupe("notebooks", [
          entree("notebooks", "/app/hub/settings/notebooks"),
          entree("notebook_team", "/app/hub/settings/notebook-team"),
          entree("notebook_requests", "/app/hub/settings/notebook-requests")
        ]),
        groupe("connexions", [
          entree("mailboxes", "/app/hub/settings/mailboxes"),
          entree("terranova", "/app/hub/settings/terranova"),
          entree("google", "/app/hub/settings/google-calendar"),
          entree("nova", "/app/hub/settings/nova"),
          entree("jetons", "/app/hub/settings/api-tokens")
        ]),
        groupe("data", [
          entree("exports", "/app/hub/settings/exports"),
          entree("trash", "/app/hub/settings/trash"),
          entree("emails", "/app/hub/settings/emails")
        ])
      ]
    }
  end

  # « Personnes et rôles » : chaque adhésion du hub, ses lentilles gouvernées
  # d'ici, et ce qu'il faut pour inviter puis affecter.
  def personnes
    memberships = hub.memberships.includes(user: [ :interface_grants, { avatar_attachment: :blob } ])
                   .order("users.first_name", "users.last_name")
    admins = memberships.count(&:admin?)
    {
      personnes: memberships.map { |m| personne(m, seul_admin: m.admin? && admins == 1) },
      lentilles: InterfaceGrant::GERABLES_DEPUIS_LE_HUB.map { |key| { cle: key, libelle: I18n.t("interface.#{key}") } },
      projets: projets_affectables,
      # ISC-614 : pendant la période calme, l'invitation crée les comptes sans
      # envoyer d'e-mail ; l'écran le dit avant qu'on invite.
      periode_calme: User.quiet_email_period?
    }
  end

  def personne(membership, seul_admin: membership.last_admin?)
    user = membership.user
    {
      membership_id: membership.id,
      user_id: user.id,
      nom: user.full_name,
      email: user.email_address,
      role: membership.role,
      projects_access: membership.projects_access,
      seul_admin: seul_admin,
      moi: user.id == lecteur.id,
      avatar_url: avatar_url(user),
      vu: vu(user),
      lentilles: InterfaceGrant::GERABLES_DEPUIS_LE_HUB.select { |key| gouverne?(user, key) }
    }
  end

  # Les groupes du hub, leurs membres et leurs projets, avec les personnes du hub
  # qu'on peut y ajouter.
  def groupes
    {
      groupes: hub.groups.order(:name).includes(:users, :projects).map do |g|
        { id: g.id, nom: g.name, handle: g.handle,
          membres: g.users.sort_by { |u| [ u.first_name.to_s, u.last_name.to_s ] }.map { |u| personne_courte(u) },
          projets: g.projects.sort_by(&:name).map { |p| { id: p.id, nom: p.name } } }
      end,
      personnes: User.where(id: hub.memberships.select(:user_id)).par_nom.map { |u| personne_courte(u) }
    }
  end

  # Les pôles du hub (créés d'office au premier passage, comme la v1) et leurs
  # règles de contribution au pot commun, de la plus récente à la plus ancienne.
  # Une règle qu'un bilan clôturé a servie ne se retire plus (`retirable`).
  def poles
    hub.ensure_default_poles!
    rules = hub.contribution_rules.includes(:closings).order(effective_from: :desc).group_by(&:pole_id)
    {
      poles: hub.poles.order(:position, :id).map do |p|
        { id: p.id, cle: p.canonical_key, libelle: p.label, actif: p.enabled,
          regles: Array(rules[p.id]).map do |r|
            { id: r.id, taux: r.rate_percent, taux_pole: r.pole_rate_percent, a_partir_du: r.effective_from.iso8601,
              retirable: r.closings.empty? }
          end }
      end
    }
  end

  # Les outils : nom pour les PROCHAINS projets, bascule immédiate dans tout le
  # hub (pour les outils basculables), et ce que la bascule entraîne au-delà
  # du projet, comme la v1.
  def outils
    usage = hub.projects_using_tool_counts
    {
      outils: Tool::KINDS.map do |kind|
        basculable = Tool.togglable_kinds.include?(kind)
        { cle: kind, nom: hub.tool_name_for(kind), nom_defaut: hub.default_tool_name_for(kind),
          nom_personnalise: hub.custom_tool_names[kind].presence,
          basculable: basculable, actif: !hub.tool_disabled?(kind),
          projets: basculable ? usage[kind].to_i : nil,
          consequence: I18n.t("ui.tools_consequence_#{kind}", default: "").presence }
      end
    }
  end

  # Les catégories que porteront les PROCHAINS projets, et les cinq d'origine.
  # Les catégories des dépenses et des recettes (v1 `/hub_settings/finance_categories`) : la liste ordonnée du
  # hub, avec le côté de chacune (dépenses, recettes, les deux). Les gestes passent par `/hub_settings/finance_categories`.
  def categories_financieres
    { categories: hub.finance_categories.ordered.map { |c| { id: c.id, libelle: c.label, cote: c.kind, actif: c.enabled } },
      cotes: FinanceCategory::KINDS }
  end

  def categories_messages
    { categories: hub.seed_message_categories, personnalisees: hub.custom_message_categories?,
      origine: MessageCategory.coded_defaults }
  end

  # Les types de réunion, leurs liens utiles (dans l'ordre) et le nombre de
  # réunions qui les portent.
  def types_reunion(host = nil)
    types = hub.meeting_types.includes(:links).order(:name)
    meetings = ScheduleEntry.where(meeting_type_id: types.map(&:id)).group(:meeting_type_id).count
    {
      types: types.map do |t|
        { id: t.id, nom: t.name, description: t.description.to_s,
          appel_sujets: t.topics_call_enabled, rappel_organisateurs: t.organizer_reminder_enabled,
          rappel_taches: t.tasks_reminder_enabled,
          reunions: meetings[t.id].to_i, page: "/app/meetings/types/#{t.id}",
          liens: t.links.map { |l| { id: l.id, libelle: l.label, url: l.url, interne: l.internal?(host) } } }
      end
    }
  end

  # C6 (partie B) : « Projets du hub », la vue de gouvernance de la v1
  # (`HubSettings::ProjectsController#index`) : les projets ouverts à tout le
  # hub, ceux sur invitation, puis les archivés ; pour chacun ses membres
  # HUMAINS (Nova est membre de tout projet, la compter ferait mentir la page)
  # et ses réglages en un geste. Jamais les modèles.
  def projets
    active = hub.projects.active.where(is_template: false).includes(:pole, :members, :project_memberships).order(:name).to_a
    open, invitation = active.partition { |p| p.access == "all_access" }
    archives = hub.projects.where(status: "archived", is_template: false).includes(:pole).order(:name)
    {
      ouverts: open.map { |p| projet(p) },
      invitation: invitation.map { |p| projet(p) },
      archives: archives.map { |p| { id: p.id, nom: p.name, page: "/app/projects/#{p.id}", pole: p.pole&.label } }
    }
  end

  # « Modèles de projet » : les modèles actifs et archivés, leurs outils.
  def modeles
    templates = hub.projects.where(is_template: true, status: %w[active archived]).includes(:tools).order(:name)
    active, archives = templates.partition { |m| m.status == "active" }
    row = ->(m) { { id: m.id, nom: m.name, page: "/app/hub/settings/templates/#{m.id}", outils: m.tools.select(&:enabled).sort_by(&:position).map(&:name) } }
    { modeles: active.map(&row), archives: archives.map(&row) }
  end

  # « Modèles de liste » : chaque modèle, sa description et ses tâches sous la
  # forme qu'on édite d'une traite (une ligne par tâche, « | J+7 » en option).
  def modeles_listes
    {
      modeles: hub.todolist_templates.ordered.includes(:items).map do |t|
        { id: t.id, nom: t.name, description: t.description.to_s, taches: t.items.size, lignes: t.items.map(&:to_line).join("\n") }
      end
    }
  end

  # C8: « Semos outlets » (v1 `HubSettings::SemosOutletsController#index`):
  # what each pole sells to its members in Semos, the vouchers to hand over, the
  # last closed ones. Every amount and label is written HERE, by the same
  # `Semos.amount` and the same translations as v1, so the screen never formats
  # a Semos amount itself. Writes: `/hub_settings/semos_outlets` and
  # `/hub_settings/semos_redemptions/{id}/honor|cancel`.
  def semos_outlets
    poles = hub.poles.order(:position, :id).to_a
    outlets = hub.semos_outlets.includes(:pole, :training_type).ordered.group_by(&:pole_id)
    pending = hub.semos_redemptions.pending.includes(:member, outlet: :pole).order(:created_at, :id)
    closed = hub.semos_redemptions.where.not(status: "pending").includes(:member, outlet: :pole).recent_first.limit(20)
    {
      open: SemosPolicy.current_for(hub).present?,
      poles: poles.map { |p| { id: p.id, label: p.label } },
      training_types: hub.training_types.order(:name).map { |t| { id: t.id, name: t.name } },
      catalogue: poles.filter_map { |p| (list = outlets[p.id]).present? && { pole: { id: p.id, label: p.label }, outlets: list.map { semos_outlet(_1) } } },
      pending: pending.map { semos_redemption(_1) },
      closed: closed.map { semos_redemption(_1) }
    }
  end

  # C8: « Marketplace » (v1 `HubSettings::MarketplaceController#show`): the
  # moderators among the hub's members and the monthly reward cap. Writes:
  # `PATCH /hub_settings/marketplace`.
  def marketplace
    pending = hub.marketplace_rewards.pending.count
    {
      candidates: member_candidates,
      moderator_ids: MarketplaceModerator.members_for(hub).pluck(:id),
      monthly_reward_cap: MarketplaceReward.monthly_cap(hub),
      pending_rewards: pending,
      pending_rewards_label: (I18n.t("marketplace.settings.pending_rewards", count: pending) if pending.positive?)
    }
  end

  # One row of « Projets » (also the answer of a project role change).
  def projet(p)
    humans = p.members.select(&:human?).sort_by { |u| u.display_name.to_s.downcase }
    roles = p.project_memberships.to_h { |pm| [ pm.user_id, pm.role ] }
    {
      id: p.id, nom: p.name, page: "/app/projects/#{p.id}", reglages_url: "/app/projects/#{p.id}/settings", pole: p.pole&.label,
      acces: p.access, membres: humans.map { |u| { id: u.id, nom: u.display_name, role: roles[u.id] } },
      nova_watch: p.nova_watch, suivi_temps: p.time_tracking_enabled,
      # Le QG a déjà son bandeau d'accueil : pas de mise en avant (null).
      mis_en_avant: p.hq? ? nil : p.featured,
      archivable: !p.hq?
    }
  end

  # C8 (part B): « Carnets » (v1 `HubSettings::CarnetsController#index`):
  # members' proposals in the editorial circuit first (their gestures live in
  # the My Semisto workshop), then drafts and online carnets with their reading
  # stats, then the declined proposals. Writes: `/hub_settings/notebooks`
  # (`Carnet#apply`, publish, unpublish, destroy).
  def notebooks
    all = hub.carnets.recent_first.includes(:authors, :proposed_by, :rich_text_description).with_attached_pdf.to_a
    proposals = all.select(&:pending_proposal?)
    declined = all.select(&:declined?)
    notebooks = all - proposals - declined
    stats = Carnet.read_stats(notebooks)
    {
      candidates: member_candidates,
      open_requests: hub.carnet_requests.unresolved.count,
      proposals: proposals.map { |c| notebook(c).merge(stage_label: I18n.t("carnets.workshop.stage.#{c.stage}"), workshop_url: "/app/member/notebooks/workshop#carnet-#{c.id}") },
      carnets: notebooks.map { |c| notebook(c).merge(stats_label: notebook_stats_label(stats[c.id], c)) },
      declined: declined.map { |c| notebook(c).merge(decline_note: c.decline_note.to_s) }
    }
  end

  # « Équipe éditoriale » (v1 `HubSettings::CarnetTeamController#show`).
  # Writes: `PATCH /hub_settings/notebook_team`.
  def notebook_team
    {
      candidates: member_candidates,
      reviewer_ids: CarnetTeamMember.members_for(hub, "reviewer").pluck(:id),
      designer_ids: CarnetTeamMember.members_for(hub, "designer").pluck(:id)
    }
  end

  # « Sujets demandés » (v1 `HubSettings::CarnetRequestsController#index`):
  # open requests most voted first, then the resolved ones. Writes:
  # `/hub_settings/notebook_requests/{id}/fulfill|close|reopen`, `DELETE`.
  def notebook_requests
    open = hub.carnet_requests.unresolved.by_votes.includes(:member, :rich_text_description).to_a
    resolved = hub.carnet_requests.resolved.order(resolved_at: :desc).includes(:member, :carnet).to_a
    {
      open: open.map do |r|
        { id: r.id, title: r.title, votes: r.votes_count,
          votes_label: "#{r.votes_count} #{I18n.t("carnets.admin.requests.votes", count: r.votes_count)}",
          asked_label: I18n.t("carnets.requests.asked_by", name: r.member&.display_name || I18n.t("carnets.requests.former_member"),
                                                           date: I18n.l(r.created_at.to_date, format: :long)),
          description_text: r.description&.to_plain_text.to_s }
      end,
      resolved: resolved.map do |r|
        state = r.fulfilled? && r.carnet ? I18n.t("carnets.admin.requests.state_fulfilled", title: r.carnet.title) : I18n.t("carnets.admin.requests.state_closed")
        { id: r.id, title: r.title, state_label: state }
      end,
      published_carnets: hub.carnets.published.order(:title).map { |c| { id: c.id, title: c.title } }
    }
  end

  private

  def notebook(notebook)
    pdf = notebook.pdf.attached? ? FileDownload.payload(notebook.pdf.blob) : nil
    {
      id: notebook.id, title: notebook.title,
      description: notebook.description&.body&.to_html.to_s,
      description_text: notebook.description&.to_plain_text.to_s,
      published: notebook.published?,
      state_label: notebook.published? ? I18n.t("carnets.admin.state_published", date: I18n.l(notebook.published_at.to_date, format: :long)) : I18n.t("carnets.admin.state_draft"),
      author_ids: notebook.authors.map(&:id),
      authors_label: notebook.authors.any? ? I18n.t("carnets.by", names: notebook.author_names.to_sentence) : I18n.t("carnets.admin.no_author"),
      proposed_label: notebook.proposal? ? I18n.t("carnets.admin.proposals.by", name: notebook.proposed_by&.display_name || I18n.t("carnets.requests.former_member"),
                                                                              date: I18n.l(notebook.created_at.to_date, format: :long)) : nil,
      pdf: pdf && pdf.merge(size_label: ActiveSupport::NumberHelper.number_to_human_size(pdf[:byte_size], locale: :fr))
    }
  end

  def notebook_stats_label(stats, notebook)
    return nil unless notebook.published?
    return I18n.t("carnets.admin.stats.none") unless stats

    [ I18n.t("carnets.admin.stats.readers", count: stats[:readers]), I18n.t("carnets.admin.stats.opens", count: stats[:opens]),
      I18n.t("carnets.admin.stats.last", date: I18n.l(stats[:last_read_at], format: :short)) ].join(" · ")
  end

  # The members a hub admin may name (moderators, editorial team, authors):
  # the hub's enrolled members, as v1 offers them (`Carnet.author_candidates`).
  def member_candidates
    Carnet.author_candidates(hub).map { |m| { id: m.id, name: m.display_name, email: m.email } }
  end

  def semos_outlet(outlet)
    t = ->(key, **opts) { I18n.t("hub_settings.semos_outlets.#{key}", **opts) }
    sale = if outlet.on_sale? then "on_sale" elsif outlet.active? then "out_of_window" else "off_sale" end
    {
      id: outlet.id, pole_id: outlet.pole_id, title: outlet.title, description: outlet.description.to_s,
      price_cents: outlet.price_cents,
      price_label: t.("amount", amount: Semos.amount(outlet.price_cents)),
      # What the edit form shows in its fields: the typed form of each amount,
      # read back by `Semos.cents_from_text` (no thousands separator).
      price_text: Semos.amount(outlet.price_cents).gsub(/[[:space:]]/, ""),
      promo_amount_cents: outlet.promo_amount_cents,
      promo_amount_text: outlet.promo_amount_cents && format("%.2f", outlet.promo_amount_cents / 100.0).tr(".", ","),
      member_yearly_cap: outlet.member_yearly_cap, pole_wide_cap: outlet.pole_wide_cap, stock: outlet.stock,
      cap_label: outlet.member_yearly_cap ? t.(outlet.pole_wide_cap? ? "cap_shared" : "cap", cap: outlet.member_yearly_cap) : t.("no_cap"),
      stock_label: outlet.stock.nil? ? t.("no_stock") : t.("stock", count: outlet.stock),
      available_from: outlet.available_from&.iso8601, available_until: outlet.available_until&.iso8601,
      active: outlet.active, sale: sale, sale_label: t.(sale),
      training_type_id: outlet.training_type_id, training_type: outlet.training_type&.name
    }
  end

  def semos_redemption(voucher)
    t = ->(key, **opts) { I18n.t("hub_settings.semos_outlets.#{key}", **opts) }
    amount = Semos.amount(voucher.amount_cents)
    member = voucher.member.display_name
    closed_label =
      case voucher.status
      when "honored" then t.("honored_on", date: I18n.l((voucher.honored_at || voucher.updated_at).to_date, format: :long))
      when "cancelled" then t.("cancelled_on", date: I18n.l((voucher.cancelled_at || voucher.updated_at).to_date, format: :long))
      end
    {
      id: voucher.id, code: voucher.code, status: voucher.status, quantity: voucher.quantity, title: voucher.title,
      pole: voucher.outlet.pole.label, member: member,
      created_on: I18n.l(voucher.created_at.to_date, format: :long),
      amount_cents: voucher.amount_cents, amount_label: t.("amount", amount: amount),
      cancel_confirm: (t.("cancel_confirm", amount: amount, name: member) if voucher.pending?),
      closed_label: closed_label
    }
  end

  def groupe(key, entries) = { cle: key, libelle: I18n.t("hub_reglages.groupes.#{key}"), entrees: entries }

  # Les catégories financières : qui a la lentille `administratio` ouvre l'écran complet de l'Administratif (ordonner,
  # supprimer, rattacher) ; tout autre admin du hub ouvre l'écran des Réglages, qui offre exactement ce que la page v1
  # `/hub_settings/finance_categories` offrait (lister, ajouter, renommer, changer de côté, activer ou désactiver).
  def url_categories_financieres
    lecteur&.granted?("administratio", hub: hub) ? "/app/administration/categories" : "/app/hub/settings/finance-categories"
  end

  def entree(key, url) = { cle: key, libelle: I18n.t("hub_reglages.entrees.#{key}"), url: url }

  def personne_courte(user) = { user_id: user.id, nom: user.full_name, email: user.email_address }

  # Les projets où l'on met quelqu'un après l'invitation : ACTIFS et non-modèles,
  # comme l'étape v1 « et maintenant, dans quels projets ? ».
  def projets_affectables
    hub.projects.active.where(is_template: false).includes(:pole).order(:name).map do |p|
      # `couleur` : la pastille du pôle de l'étape (v1 `pole_color(projet)`, même palette, même repli).
      { id: p.id, nom: p.name, couleur: DashboardHelper::POLE_HEX[p.pole&.canonical_key] || "#5b5781" }
    end
  end

  # Même règle que `InterfaceGrant.gouverne_par`, lue sur les grants déjà chargés.
  def gouverne?(user, key)
    user.interface_grants.any? do |g|
      g.interface == key &&
        (InterfaceGrant::GLOBAL_INTERFACES.include?(key) ? g.hub_id.nil? && g.source_hub_id == hub.id : g.hub_id == hub.id)
    end
  end

  def avatar_url(user)
    return nil unless user.avatar.attached?
    return CHEMINS.rails_blob_path(user.avatar, only_path: true) unless user.avatar.variable?

    CHEMINS.rails_representation_path(user.avatar_variant, only_path: true)
  end

  # « Vu en ligne : il y a 3 jours », comme `last_seen_label` de la v1.
  def vu(user)
    return I18n.t("ui.personne_jamais_vu") if user.last_seen_at.blank?

    I18n.t("ui.personne_vu_en_ligne", time: ActionController::Base.helpers.time_ago_in_words(user.last_seen_at))
  end
end
