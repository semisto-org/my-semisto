require "test_helper"

# #770 — le PANNEAU de pointage de la barre du bas, sa saisie rapide et l'écran
# d'édition qui n'existait nulle part avant.
#
# Le geste que ces tests gardent : pointer sans quitter ce qu'on fait. Tout ce
# qui oblige à repartir ailleurs — une redirection, un panneau qui se referme,
# une saisie perdue sur une erreur — est le défaut que l'issue nommait.
class TimesheetTrayTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    @user = users(:one)
    @other_one = users(:two)
    sign_in_as @user
    post switch_hub_path(@hub)

    @project = project!(name: "Verger de Yvoir")
    @without_tracking = project!(name: "Chantier sans suivi", time_tracking: false)
  end

  def project!(name:, hub: @hub, time_tracking: true, member: @user, kind: "circle")
    p = Project.create!(hub: hub, name: name, kind: kind, creator: @user,
                        time_tracking_enabled: time_tracking)
    p.project_memberships.find_or_create_by!(user: member) if member
    p
  end

  def pointer!(project: @project, user: @user, worked_on: Date.current, hours: 2, kilometers: 0, billable: true)
    Recording.compose!(bucket: project, creator: user,
                       recordable: Timesheet.new(user: user, worked_on: worked_on, hours: hours,
                                                 kilometers: kilometers, billable: billable),
                       title: "#{user.display_name} — #{hours} h").recordable
  end

  # Le frame du tray : sans lui, la réponse est une redirection et la page bouge.
  def panel_header = { "Turbo-Frame" => "tray-timesheets" }

  # ── Le panneau ─────────────────────────────────────────────────────────────

  # #883 — LE PANNEAU N'EST PLUS UN REGISTRE. Michael, 2026-08-24 : « n'affiche
  # pas les derniers timesheets. Uniquement le formulaire. » C'est la décision
  # d'origine menée à son terme (ISC-626 : « le geste qu'on fait EN PASSANT ») —
  # la relecture vit sur `/my/timesheets`, derrière « Voir tout », qui reste.
  test "le panneau porte le formulaire et « Voir tout », et RIEN d'autre" do
    pointer!(hours: 3, worked_on: Date.current - 1)

    get my_timesheets_tray_path
    assert_response :success

    assert_select "[data-testid=tray-timesheet-form]", 1
    assert_select "[data-testid=tray-row]", 0, "plus de liste dans le panneau (#883)"
    # Le piège déjà payé une fois sur les cinq panneaux : sans `_top`, la page
    # complète se charge DANS le panneau de 320 px.
    assert_select "[data-testid=tray-see-all][data-turbo-frame=_top]", 1
    assert_select "[data-testid=tray-see-all]", text: "Toutes mes heures"
  end

  # #883 — LE TROU TROUVÉ EN ÉCRIVANT LE TEST SYSTÈME. `refuser` posait bien
  # `@erreur`, mais elle n'était rendue qu'À L'INTÉRIEUR de la branche « il y a
  # des projets ». Couper le suivi du temps du dernier projet pointable pendant
  # qu'un panneau est ouvert faisait donc échouer la saisie EN SILENCE — le
  # défaut même que cette issue corrige, survivant du côté erreur.
  test "un refus se dit même quand il ne reste plus aucun projet pointable" do
    @project.update!(time_tracking_enabled: false)

    assert_no_difference -> { Timesheet.count } do
      post my_timesheets_entry_path,
           params: { project_id: @project.id, timesheet: { worked_on: Date.current, hours: "2" } },
           headers: panel_header
    end

    assert_select "[data-testid=tray-timesheet-no-project]", 1, "il n'y a effectivement plus rien à pointer"
    assert_select "[data-testid=tray-timesheet-error]", 1, "…et le refus se dit QUAND MÊME"
  end

  test "le bouton dit « Enregistrer », pas « Pointer »" do
    get my_timesheets_tray_path
    assert_select "[data-testid=tray-timesheet-submit][value=?]", I18n.t("ui.tray_timesheet_enregistrer")
    assert_select "[data-testid=tray-timesheet-submit][value=?]", "Pointer", 0
  end

  test "sans aucune ligne, le panneau ne dit pas « vide » — il n'est pas une liste" do
    get my_timesheets_tray_path

    assert_select "[data-testid=tray-empty]", 0,
      "un état vide sous une carte de saisie dirait le contraire de ce que le panneau fait"
    assert_select "[data-testid=tray-timesheet-form]", 1
  end

  test "la My Bar porte le tray Timesheets, plus un lien qui s'en va" do
    get root_path(ancienne: 1)

    assert_select "[data-testid=tray-timesheets]", 1
    assert_select "[data-testid=tray-toggle-timesheets][aria-label=?]", I18n.t("my_bar.timesheets")
    assert_select "[data-testid=my-bar-link-timesheets]", 0,
      "Timesheets n'est plus un lien qui quitte la page"
  end

  # ── La date : préremplie, et corrigeable ───────────────────────────────────

  test "le champ date est prérempli à aujourd'hui" do
    get my_timesheets_tray_path

    assert_select "[data-testid=tray-timesheet-date][value=?]", Date.current.to_s
  end

  # ISC-898 (#1036, Michael 2026-09-02 : « affiche l'input date en plus grand,
  # on ne le voit pas bien »). Le champ quitte le registre du TAMPON — nu au
  # repos, 13 px, liseré transparent — pour celui des champs de l'app. Ce banc-ci
  # garde la classe ; la TAILLE, elle, se mesure au navigateur
  # (`timesheet_tray_1036_test`), parce qu'une classe n'est pas une hauteur.
  test "le champ date porte le registre des champs de l'app, plus celui du tampon" do
    get my_timesheets_tray_path

    classes = css_select("[data-testid=tray-timesheet-date]").sole["class"].to_s.split
    assert_includes classes, "input", "la date n'est pas dans le registre `.input` des champs"
    assert_not_includes classes, "tn-stamp", "le registre du tampon est encore posé sur la date"
    # Et le champ reste ce qu'il était par ailleurs : requis, daté, étiqueté.
    assert_select "[data-testid=tray-timesheet-date][type=date][required]", 1
    assert_select "[data-testid=tray-timesheet-date][aria-label=?]", I18n.t("ui.tray_timesheet_date")
  end

  test "pointer à une AUTRE date crée la ligne à cette date-là" do
    yesterday = Date.current - 1

    assert_difference -> { Timesheet.count }, 1 do
      post my_timesheets_entry_path,
           params: { project_id: @project.id, timesheet: { worked_on: yesterday, hours: "1.5" } },
           headers: panel_header
    end

    assert_equal yesterday, Timesheet.order(:created_at).last.worked_on
  end

  test "une date vide ne crée rien et revient dans le panneau" do
    assert_no_difference -> { Timesheet.count } do
      post my_timesheets_entry_path,
           params: { project_id: @project.id, timesheet: { worked_on: "", hours: "2" } },
           headers: panel_header
    end

    assert_response :unprocessable_entity
    assert_select "[data-testid=tray-timesheet-error]", 1
    # #883 — et surtout PAS de confirmation : les deux ensemble se contrediraient.
    assert_select "[data-testid=tray-timesheet-saved]", 0
    assert_select "[data-testid=tray-timesheet-form]", 1
  end

  # ── La saisie ──────────────────────────────────────────────────────────────

  test "une saisie valide crée la ligne et rend le panneau, pas une redirection" do
    assert_difference -> { Timesheet.count }, 1 do
      post my_timesheets_entry_path,
           params: { project_id: @project.id,
                     timesheet: { worked_on: Date.current, hours: "2.25", kilometers: "12", billable: "1" } },
           headers: panel_header
    end

    assert_response :success
    ts = Timesheet.order(:created_at).last
    assert_equal @user, ts.user
    assert_equal @project, ts.recording.bucket
    assert_equal 2.25, ts.hours.to_f
    assert_equal 12, ts.kilometers
    assert ts.billable?

    # La réponse EST le panneau — donc il RESTE OUVERT : on peut pointer une
    # seconde ligne sans le rouvrir (#883, critère 6).
    assert_select "turbo-frame#tray-timesheets", 1
    # #883 — ET LA CONFIRMATION. C'est le défaut que Michael décrit : la ligne
    # était déjà créée, c'est le RETOUR qui manquait. Un test qui vérifierait
    # seulement la création en base ne verrait rien.
    assert_select "[data-testid=tray-timesheet-saved]", 1
    assert_select "[data-testid=tray-timesheet-saved]", text: /#{I18n.t("ui.tray_timesheet_saved")}/
    assert_select "[data-testid=tray-timesheet-error]", 0, "une réussite ne s'annonce pas en erreur"
    # …et le formulaire est revenu vierge, prêt pour la seconde saisie.
    assert_select "[data-testid=tray-timesheet-date][value=?]", Date.current.to_s
    assert_select "[data-testid=tray-timesheet-hours][value]", 0,
      "le champ heures repart vide, sinon la seconde saisie recopie la première"
  end

  test "Semos se pointe aussi (le libellé change, la valeur soumise non)" do
    get my_timesheets_tray_path
    assert_select "[data-testid=tray-timesheet-volunteer] + span", text: I18n.t("ui.semos")
    assert_select "[data-testid=tray-timesheet-form]", text: /bénévole/i, count: 0

    post my_timesheets_entry_path,
         params: { project_id: @project.id, timesheet: { worked_on: Date.current, hours: "4", billable: "0" } },
         headers: panel_header

    assert_not Timesheet.order(:created_at).last.billable?
  end

  # Michael, 2026-10-28 — retouches de la modale.
  test "la modale s'intitule « Nouveau timesheet » et part sur Semos" do
    get my_timesheets_tray_path
    assert_select "h2, h3, p, span", text: I18n.t("ui.tray_timesheet_titre")
    assert_select "[data-testid=tray-timesheet-volunteer][checked]", 1
    assert_select "[data-testid=tray-timesheet-billable][checked]", 0
  end

  test "un « ? » explique les heures hors forfait client" do
    get my_timesheets_tray_path
    assert_select "[data-testid=tray-timesheet-beyond-row] [data-testid=tray-timesheet-beyond-help]", 1
    assert_select "[data-testid=tray-timesheet-beyond-tip][role=tooltip]",
                  text: I18n.t("ui.hors_forfait_client_aide")
    assert_select "label [data-testid=tray-timesheet-beyond-help]", 0,
                  "hors du libellé : cliquer le « ? » ne coche pas la case"
  end

  test "la confirmation remercie et mène à tous ses timesheets" do
    post my_timesheets_entry_path,
         params: { project_id: @project.id, timesheet: { worked_on: Date.current, hours: "1", billable: "0" } },
         headers: panel_header
    assert_select "[data-testid=tray-timesheet-saved]", text: /Merci, ton timesheet est enregistré/
    assert_select "[data-testid=tray-timesheet-saved-link][href=?][data-turbo-frame=_top]", my_timesheets_path,
                  text: I18n.t("ui.tray_timesheet_saved_link")
  end

  # Michael, 2026-10-28 — les timesheets du jour dans la modale, pour éviter
  # les doublons ; le bouton de la My Bar ne compte plus les heures.
  test "la modale liste les timesheets du jour, et seulement eux" do
    get my_timesheets_tray_path
    assert_select "[data-testid=tray-timesheet-today]", 0, "rien aujourd'hui : rien d'affiché"

    pointer!(hours: 2, billable: true)
    pointer!(hours: 1.5, billable: false)
    pointer!(hours: 4, worked_on: Date.yesterday)
    get my_timesheets_tray_path
    assert_select "[data-testid=tray-timesheet-today-row]", 2
    assert_select "[data-testid=tray-timesheet-today-total]", text: "3,5 h"
    assert_select "[data-testid=tray-timesheet-today]", text: /Verger de Yvoir/
  end

  test "après un enregistrement, la nouvelle ligne rejoint la liste du jour" do
    post my_timesheets_entry_path,
         params: { project_id: @project.id, timesheet: { worked_on: Date.current, hours: "2", billable: "0", description: "Taille" } },
         headers: panel_header
    assert_select "[data-testid=tray-timesheet-today-row]", 1
    assert_select "[data-testid=tray-timesheet-today-row]", text: /Taille/
  end

  test "le bouton « Timesheet + » de la My Bar ne compte plus les heures du jour" do
    pointer!(hours: 2, billable: true)
    get root_path(ancienne: 1)
    assert_select "[data-testid=tray-toggle-timesheets]", 1
    assert_select "[data-testid=my-bar-pointe]", 0
    assert_select "[data-testid=tray-toggle-timesheets]", text: /2 h/, count: 0
  end

  test "les kilomètres sont optionnels et valent zéro" do
    post my_timesheets_entry_path,
         params: { project_id: @project.id, timesheet: { worked_on: Date.current, hours: "1" } },
         headers: panel_header

    assert_equal 0, Timesheet.order(:created_at).last.kilometers
  end

  # ── #1139 — la NOTE de la ligne ────────────────────────────────────────────

  # Michael, 2026-09-06, au lendemain du Semisto Day : « il nous faut aussi un
  # champ texte pour mettre une note courte ». Le champ vivait déjà au modèle et
  # s'affichait déjà partout ; il ne se SAISISSAIT nulle part dans le tiroir —
  # c'est-à-dire au seul endroit où l'on pointe vraiment.

  test "le tiroir porte un champ Note, borné et facultatif" do
    get my_timesheets_tray_path

    assert_select "[data-testid=tray-timesheet-note]", 1
    assert_select "[data-testid=tray-timesheet-note][maxlength=?]", Timesheet::NOTE_MAX.to_s, 1,
      "sans maxlength, le champ laisse taper une tirade que le serveur refusera ensuite"
    assert_select "[data-testid=tray-timesheet-note][placeholder=?]", I18n.t("ui.tray_timesheet_note_placeholder")
    assert_select "[data-testid=tray-timesheet-note][required]", 0,
      "la note est facultative — un champ requis ferait mentir la saisie (règle #749)"
    # Le nom soumis est celui que `timesheet_params` permet déjà : aucune
    # seconde route, aucun paramètre inventé pour ce champ.
    assert_select "input[name=?]", "timesheet[description]", 1
  end

  test "la note se pointe depuis le tiroir et se relit dans « Mes heures » et le Reporting" do
    assert_difference -> { Timesheet.count }, 1 do
      post my_timesheets_entry_path,
           params: { project_id: @project.id,
                     timesheet: { worked_on: Date.current, hours: "6", description: "Semisto Day" } },
           headers: panel_header
    end

    assert_response :success
    assert_equal "Semisto Day", Timesheet.order(:created_at).last.description

    # Là où les notes des lignes existantes s'écrivent déjà — même endroit, même
    # gabarit : « date · projet · note ».
    get my_timesheets_path(ancienne: 1)
    assert_select "[data-testid=timesheet-row]", text: /Semisto Day/

    get project_reporting_path(@project, ancienne: 1)
    assert_select "div", text: /Semisto Day/
  end

  test "une saisie sans note s'enregistre comme avant" do
    assert_difference -> { Timesheet.count }, 1 do
      post my_timesheets_entry_path,
           params: { project_id: @project.id, timesheet: { worked_on: Date.current, hours: "2", description: "" } },
           headers: panel_header
    end

    assert_response :success
    assert_predicate Timesheet.order(:created_at).last.description.to_s, :empty?
  end

  test "après un refus, la note tapée survit dans le formulaire" do
    assert_no_difference -> { Timesheet.count } do
      post my_timesheets_entry_path,
           params: { project_id: @project.id,
                     timesheet: { worked_on: Date.current, hours: "0", description: "Semisto Day" } },
           headers: panel_header
    end

    assert_response :unprocessable_entity
    assert_select "[data-testid=tray-timesheet-note][value=?]", "Semisto Day", 1,
      "retaper la note parce qu'on a oublié les heures est la punition qui fait renoncer à pointer"
  end

  test "après une réussite, le champ Note repart vide" do
    post my_timesheets_entry_path,
         params: { project_id: @project.id,
                   timesheet: { worked_on: Date.current, hours: "2", description: "Semisto Day" } },
         headers: panel_header

    assert_response :success
    assert_select "[data-testid=tray-timesheet-saved]", 1
    assert_select "[data-testid=tray-timesheet-note][value]", 0,
      "sinon la seconde saisie recopie la note de la première"
  end

  test "une note trop longue ne crée rien et le panneau le dit" do
    assert_no_difference -> { Timesheet.count } do
      post my_timesheets_entry_path,
           params: { project_id: @project.id,
                     timesheet: { worked_on: Date.current, hours: "2", description: "x" * (Timesheet::NOTE_MAX + 1) } },
           headers: panel_header
    end

    assert_response :unprocessable_entity
    assert_select "[data-testid=tray-timesheet-error]", 1
  end

  test "des heures nulles ou vides ne créent rien et gardent la saisie" do
    [ "0", "" ].each do |value|
      assert_no_difference -> { Timesheet.count } do
        post my_timesheets_entry_path,
             params: { project_id: @project.id,
                       timesheet: { worked_on: Date.current, hours: value, kilometers: "42" } },
             headers: panel_header
      end

      assert_response :unprocessable_entity
      assert_select "[data-testid=tray-timesheet-error]", 1
      # La saisie survit : retaper quatre champs pour un oubli fait renoncer à pointer.
      assert_select "[data-testid=tray-timesheet-km][value=?]", "42"
    end
  end

  # ── Les gardes ─────────────────────────────────────────────────────────────

  test "un projet sans suivi du temps n'est pas proposé, et un id forcé ne crée rien" do
    get my_timesheets_tray_path
    assert_select "[data-testid=tray-timesheet-project] option[value=?]", @without_tracking.id.to_s, 0

    assert_no_difference -> { Timesheet.count } do
      post my_timesheets_entry_path,
           params: { project_id: @without_tracking.id, timesheet: { worked_on: Date.current, hours: "2" } },
           headers: panel_header
    end
    assert_response :unprocessable_entity
  end

  test "un projet d'un autre hub est un 404, pas une ligne" do
    elsewhere = project!(name: "Bosc Català", hub: @other_hub)

    assert_no_difference -> { Timesheet.count } do
      post my_timesheets_entry_path,
           params: { project_id: elsewhere.id, timesheet: { worked_on: Date.current, hours: "2" } },
           headers: panel_header
    end
    assert_response :not_found
  end

  # ISC-444 — un ADMIN de hub voit tous ses projets ; c'est donc un MEMBRE qu'il
  # faut mettre devant un `invite_only` où il n'est pas invité pour éprouver la
  # garde. Tester avec users(:one), admin de Wallonie, aurait rendu vert un test
  # qui ne prouvait rien.
  test "un projet du hub auquel je n'ai pas accès est un 404" do
    private = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle", creator: @user,
                            time_tracking_enabled: true, access: "invite_only")
    private.project_memberships.where(user: @other_one).destroy_all
    assert_not Membership.exists?(user: @other_one, hub: @hub, role: "admin"), "le témoin doit être un simple membre"

    sign_in_as @other_one
    post switch_hub_path(@hub)

    get my_timesheets_tray_path
    assert_select "[data-testid=tray-timesheet-project] option[value=?]", private.id.to_s, 0

    assert_no_difference -> { Timesheet.count } do
      post my_timesheets_entry_path,
           params: { project_id: private.id, timesheet: { worked_on: Date.current, hours: "2" } },
           headers: panel_header
    end
    assert_response :not_found
  end

  # #883 — « le panneau ne montre que MES heures » et « il s'arrête à huit
  # lignes » ont été RETIRÉS avec la liste qu'ils mesuraient. Ils ne couvraient
  # pas une régression possible : la liste n'existe plus. L'isolation qu'ils
  # gardaient reste tenue, à l'écran plein, par `Reports::TimesheetQuery`
  # (`person:` + `Recording.visible_to`) — voir `my_timesheets` et le Reporting.

  # ── Le chantier qu'on vient de créer ───────────────────────────────────────

  # #1284 — LE DÉFAUT D'ERIC, DE BOUT EN BOUT. Retour du 2026-09-05 : « les jobs
  # n'apparaissent pas dans la liste pour les time sheets ». Un chantier créé DANS
  # Terranova naissait avec `time_tracking_enabled` à `false` (le défaut de la
  # colonne) ; le sélecteur, borné par la règle #112, ne le proposait donc jamais,
  # et seul un admin du hub pouvait le corriger projet par projet. Les huit
  # chantiers dont Eric est membre étaient tous dans ce cas : son sélecteur ne
  # portait pas un seul chantier.
  #
  # Le parcours est joué par l'ÉCRAN et non par `Project.create!` : c'est le chemin
  # qu'a pris Eric, et c'est le seul qui prouve que la règle vaut là où l'on crée
  # vraiment un chantier. Sans le correctif, le groupe « Design » est absent.
  test "un chantier créé à l'écran est proposé au pointage sans geste d'admin" do
    post projects_path, params: { project: { name: "Jardin-forêt des Griants", kind: "design" } }
    worksite = Project.find_by!(name: "Jardin-forêt des Griants")
    assert worksite.design?

    get my_timesheets_tray_path

    groups = css_select("[data-testid=tray-timesheet-project] optgroup").map { |g| g["label"] }
    assert_includes groups, I18n.t("enums.project_kind.design"),
      "le groupe des chantiers manque au sélecteur — c'est le défaut de #1284"
    assert_select "[data-testid=tray-timesheet-project] option[value=?]", worksite.id.to_s, 1

    # Et pointer dessus aboutit vraiment : le sélecteur ne propose pas un projet
    # que le serveur refuserait ensuite (`timesheets#create` applique la même règle).
    assert_difference "Timesheet.count", 1 do
      post my_timesheets_entry_path,
           params: { project_id: worksite.id, timesheet: { worked_on: Date.current, hours: "2" } },
           headers: panel_header
    end
  end

  # ── L'ordre du sélecteur : groupé par type, puis alphabétique ──────────────

  # Remplace l'ordre PAR USAGE de #770 (demande Michael, 2026-08-21). Celui-ci
  # mettait le chantier d'où l'on sort en tête, au prix d'une liste dont la
  # position changeait à chaque pointage. Le sélecteur a maintenant une
  # recherche : retrouver un projet ne dépend plus de deviner sa place.
  test "les projets sont groupés par type, alphabétiques dans chaque groupe" do
    zebre  = project!(name: "Zèbre")
    abeille = project!(name: "Abeille")
    training = project!(name: "Cursus 2026", kind: "academy")

    get my_timesheets_tray_path

    groups = css_select("[data-testid=tray-timesheet-project] optgroup").map { |g| g["label"] }
    assert_equal groups.sort_by(&:downcase), groups, "les groupes sont alphabétiques"
    assert_includes groups, I18n.t("enums.project_kind.circle")
    assert_includes groups, I18n.t("enums.project_kind.academy")

    within = ->(kind) { css_select(%([data-testid=tray-timesheet-project] optgroup[label="#{I18n.t("enums.project_kind.#{kind}")}"] option)).map(&:text) }
    circle = within.call("circle")
    assert_equal circle.sort_by(&:downcase), circle, "alphabétique dans le groupe"
    assert_operator circle.index("Abeille"), :<, circle.index("Zèbre")

    # Le projet de formation est dans SON groupe, pas mélangé aux cercles.
    assert_not_includes circle, training.name
    assert_includes within.call("academy"), "Cursus 2026"
  end

  # `Project.accessible_to` ne regarde pas le statut : un projet archivé restait
  # proposé à la saisie. Pointer des heures sur un chantier rangé n'a aucun sens.
  test "un projet ARCHIVÉ n'est pas proposé, et un id forcé ne crée rien" do
    range = project!(name: "Chantier rangé")
    range.update!(status: "archived")

    get my_timesheets_tray_path
    assert_select "[data-testid=tray-timesheet-project] option[value=?]", range.id.to_s, 0

    assert_no_difference "Timesheet.count" do
      post my_timesheets_entry_path,
           params: { project_id: range.id, timesheet: { worked_on: Date.current, hours: "3" } },
           headers: panel_header
    end
    assert_select "[data-testid=tray-timesheet-error]", text: I18n.t("flash.timesheets.archived")
  end

  test "un projet à la CORBEILLE n'est pas proposé non plus" do
    discarded = project!(name: "Chantier jeté")
    discarded.update!(status: "trashed")

    get my_timesheets_tray_path
    assert_select "[data-testid=tray-timesheet-project] option[value=?]", discarded.id.to_s, 0
  end

  # ── Le sélecteur enrichi ───────────────────────────────────────────────────

  # Amélioration progressive : le `<select>` reste la source de vérité soumise,
  # et le contrôleur `select-search` lit SES groupes. Le banc garde le contrat
  # que le JS attend — sans quoi le champ de recherche piloterait un vide.
  test "le sélecteur porte sa recherche, par-dessus un select qui reste soumis" do
    get my_timesheets_tray_path

    picker = css_select("[data-testid=tray-timesheet-project-picker]").sole
    assert_includes picker["data-controller"].to_s.split, "select-search"
    assert_equal "select", css_select("[data-testid=tray-timesheet-project]").sole["data-select-search-target"]
    assert_select "[data-testid=tray-timesheet-project-search]"
    assert_select "[data-testid=tray-timesheet-project-button]"
    # Le select natif n'est PAS retiré du DOM : sans JS, il marche tel quel.
    assert_select "select[name=project_id]"
  end

  # ISC-917 (#1036) — UN CHAMP, UN CHEVRON. Le bouton qui remplace le `<select>`
  # quand `select-search` s'active portait `.select-sm`, donc le chevron en
  # `background-image` que la classe dessine pour TOUS les champs, ET un second
  # chevron écrit dans le balisage. Deux chevrons côte à côte, vus en capture.
  #
  # C'est le balisage qui cède : retirer l'image de fond pour ce seul bouton
  # ferait diverger son alignement de celui des autres sélecteurs.
  #
  # Ce banc-ci prouve l'état SANS JavaScript — celui que le serveur rend, avec
  # le bouton encore `hidden` et le `<select>` natif aux commandes. L'état AVEC
  # JavaScript est mesuré au navigateur (`timesheet_tray_1036_test`), où le
  # chevron de fond se vérifie par `getComputedStyle`.
  test "le bouton du sélecteur n'écrit plus de chevron : celui du registre suffit" do
    get my_timesheets_tray_path

    button = css_select("[data-testid=tray-timesheet-project-button]").sole
    assert_includes button["class"].to_s.split, "select-sm",
      "le bouton a quitté le registre des champs — c'est son chevron de fond qui partirait avec"
    assert_empty button.css("svg"), "le chevron du balisage est toujours là (deux chevrons, ISC-917)"

    # Sans JS, c'est le `<select>` natif qui a la main, et il porte le sien —
    # peint par la même classe, donc au même endroit.
    assert_select "[data-testid=tray-timesheet-project-button][hidden]", 1
    assert_includes css_select("[data-testid=tray-timesheet-project]").sole["class"].to_s.split, "select-sm"
  end

  # La garde de non-régression du sélecteur SŒUR (`shared/_project_field`), qui
  # avait rencontré ce piège avant nous et l'avait écrit dans son propre
  # commentaire. Le relevé de la PR dit qu'il n'y a que ces deux boutons de ce
  # genre dans l'app ; ce banc empêche le second de repartir en arrière.
  test "le sélecteur de projet du filtre d'activité ne porte pas de chevron non plus" do
    get activity_feed_path
    assert_response :success

    buttons = css_select("[data-select-search-target=button]")
    assert_operator buttons.size, :>=, 1, "l'écran ne rend plus de bouton `select-search` : le banc ne garde rien"
    buttons.each do |button|
      assert_empty button.css("svg"),
        "un bouton `select-search` réécrit un chevron par-dessus celui de `.select-sm` (ISC-917)"
    end
  end

  # ── Aucun projet présélectionné ────────────────────────────────────────────

  # Michael, 2026-09-06, après la démo du Semisto Day : « dans le formulaire
  # d'ajout de timesheet de My Bar, il ne faut pas pré-sélectionner un projet ».
  # Le panneau posait le PREMIER de la liste comme choix par défaut — or le
  # premier n'est pas « le bon », c'est juste le premier : des heures partaient
  # sur un projet que personne n'avait choisi.
  test "le panneau ne présélectionne aucun projet : une invite, et le champ est requis" do
    project!(name: "Abeille") # alphabétiquement premier : c'est LUI qui était présélectionné

    get my_timesheets_tray_path

    assert_select "[data-testid=tray-timesheet-project][required]", 1
    assert_select "[data-testid=tray-timesheet-project] option[selected]", 1
    assert_select "[data-testid=tray-timesheet-project] option[selected][value='']",
                  text: I18n.t("ui.tray_timesheet_projet_choisir")
    # L'invite est marquée pour `select-search`, qui ne doit pas en faire une ligne.
    assert_select "[data-testid=tray-timesheet-project] option[value=''][data-placeholder]", 1
    assert_select "[data-testid=tray-timesheet-project] option[selected]:not([value=''])", 0,
      "un projet est encore présélectionné"
  end

  # Le `required` du select natif n'est pas une garde : avec `select-search`,
  # c'est un bouton qu'on clique. L'invite soumise doit être REFUSÉE avec un
  # message — et `find("")` aurait fait un 404 muet.
  test "sans projet, rien n'est créé, le panneau le dit et garde la saisie" do
    assert_no_difference -> { Timesheet.count } do
      post my_timesheets_entry_path,
           params: { project_id: "", timesheet: { worked_on: Date.current, hours: "2", kilometers: "7" } },
           headers: panel_header
    end

    assert_response :unprocessable_entity
    assert_select "[data-testid=tray-timesheet-error]", text: I18n.t("flash.timesheets.projet_manquant")
    assert_select "[data-testid=tray-timesheet-saved]", 0
    # Les heures re-rendent en décimal (« 2.0 ») : on compare la VALEUR.
    assert_equal 2.0, css_select("[data-testid=tray-timesheet-hours]").sole["value"].to_f
    assert_select "[data-testid=tray-timesheet-km][value=?]", "7"
    # …et toujours aucun projet posé à sa place.
    assert_select "[data-testid=tray-timesheet-project] option[selected][value='']", 1
  end

  # Un refus garde le projet CHOISI : c'est la saisie qui survit, pas un défaut
  # qui revient.
  test "un refus garde le projet choisi" do
    assert_no_difference -> { Timesheet.count } do
      post my_timesheets_entry_path,
           params: { project_id: @project.id, timesheet: { worked_on: Date.current, hours: "0" } },
           headers: panel_header
    end

    assert_select "[data-testid=tray-timesheet-project] option[selected]", 1
    assert_select "[data-testid=tray-timesheet-project] option[selected][value=?]", @project.id.to_s
  end

  # Et la saisie survit AUSSI aux refus qui venaient avant elle (projet archivé,
  # sans suivi) : elle est construite avant les gardes, maintenant.
  test "un refus pour projet archivé garde les heures tapées" do
    range = project!(name: "Chantier rangé")
    range.update!(status: "archived")

    post my_timesheets_entry_path,
         params: { project_id: range.id, timesheet: { worked_on: Date.current, hours: "3", kilometers: "9" } },
         headers: panel_header

    assert_select "[data-testid=tray-timesheet-error]", text: I18n.t("flash.timesheets.archived")
    assert_equal 3.0, css_select("[data-testid=tray-timesheet-hours]").sole["value"].to_f
    assert_select "[data-testid=tray-timesheet-km][value=?]", "9"
  end

  test "sans panneau ni projet, on revient sur « Mes heures » avec le message" do
    post my_timesheets_entry_path, params: { project_id: "", timesheet: { worked_on: Date.current, hours: "2" } }

    assert_redirected_to my_timesheets_path
    assert_equal I18n.t("flash.timesheets.projet_manquant"), flash[:alert]
  end

  # ── L'édition ──────────────────────────────────────────────────────────────

  # #883 — « chaque ligne du panneau mène à son édition » est retiré : il n'y a
  # plus de ligne dans le panneau. L'édition elle-même n'a pas bougé — les tests
  # ci-dessous l'exercent depuis son écran.

  test "j'édite mes heures — date comprise" do
    ts = pointer!(hours: 2, kilometers: 5, billable: true)
    before_yesterday = Date.current - 2

    get edit_timesheet_path(ts.recording, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=timesheet-edit-form]", 1

    patch timesheet_path(ts.recording),
          params: { timesheet: { worked_on: before_yesterday, hours: "3.5", kilometers: "18",
                                 billable: "0", description: "Taille des pommiers", phase: "Entretien" } }
    assert_redirected_to my_timesheets_path

    ts.reload
    assert_equal before_yesterday, ts.worked_on
    assert_equal 3.5, ts.hours.to_f
    assert_equal 18, ts.kilometers
    assert_not ts.billable?
    assert_equal "Taille des pommiers", ts.description
    assert_equal "Entretien", ts.phase
    # Le titre du recording porte les heures : il mentirait après une correction.
    assert_match "3.5", ts.recording.reload.title
  end

  test "une édition invalide ré-affiche le formulaire sans rien casser" do
    ts = pointer!(hours: 2)

    patch timesheet_path(ts.recording), params: { timesheet: { worked_on: Date.current, hours: "0" } }

    assert_response :unprocessable_entity
    assert_select "[data-testid=timesheet-edit-error]", 1
    assert_equal 2.0, ts.reload.hours.to_f
  end

  test "les heures d'autrui sont un 404, en lecture comme en écriture" do
    own = pointer!(user: @other_one)

    get edit_timesheet_path(own.recording, ancienne: 1)
    assert_response :not_found

    patch timesheet_path(own.recording), params: { timesheet: { hours: "99" } }
    assert_response :not_found
    assert_equal 2.0, own.reload.hours.to_f
  end

  # #749 — le verrou anti-double-remboursement.
  test "les kilomètres d'une ligne déjà remboursée ne bougent plus" do
    ts = pointer!(kilometers: 30)
    ts.update!(mileage_claim: MileageClaim.create!(
      hub: @hub, user: @user, structure: structures(:semisto_asbl),
      period: Date.current.strftime("%Y-%m"), kilometers: 30, sequence_number: 1))

    get edit_timesheet_path(ts.recording, ancienne: 1)
    assert_select "[data-testid=timesheet-km-locked]", 1
    assert_select "[data-testid=timesheet-edit-km][disabled]", 1

    # Et le champ désactivé n'est pas la garde : un POST forgé ne rouvre rien.
    patch timesheet_path(ts.recording),
          params: { timesheet: { worked_on: ts.worked_on, hours: "2", kilometers: "999" } }
    assert_equal 30, ts.reload.kilometers
  end

  test "la suppression passe par la corbeille de la spine, et se confirme" do
    ts = pointer!

    get edit_timesheet_path(ts.recording, ancienne: 1)
    # `button_to ... form: { data: … }` pose les attributs sur le FORM, pas sur
    # le bouton — c'est le formulaire que Turbo intercepte pour confirmer.
    assert_select "form[data-testid=timesheet-delete][data-turbo-confirm]", 1

    patch trash_recording_path(ts.recording)
    assert_equal "trashed", ts.recording.reload.status
    # Restaurable comme n'importe quel recording — c'est tout l'intérêt de passer
    # par la corbeille de la spine plutôt que par un `destroy`.
    assert_not_nil ts.recording.trashed_at
  end

  # ── Modifier / supprimer depuis « Mes heures » ─────────────────────────────
  #
  # L'écran d'édition existait, corbeille comprise, mais seule la fiche d'un
  # événement y menait. Et la corbeille, elle, laissait passer n'importe quel
  # membre qui voyait la ligne : la règle « ses propres heures » ne vivait que
  # dans l'écran d'édition.

  test "chaque ligne de « Mes heures » offre Modifier et Supprimer" do
    ts = pointer!

    get my_timesheets_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=timesheet-row] a[data-testid=timesheet-row-edit][href=?]",
                  edit_timesheet_path(ts.recording), 1
    assert_select "[data-testid=timesheet-row] form[data-testid=timesheet-row-delete][data-turbo-confirm]", 1
  end

  test "supprimer depuis « Mes heures » revient sur la même plage" do
    ts = pointer!

    patch trash_recording_path(ts.recording, from: "2026-01-01", to: "2026-03-31")
    assert_equal "trashed", ts.recording.reload.status
    assert_redirected_to my_timesheets_path(from: "2026-01-01", to: "2026-03-31")

    # L'adresse de retour est un écran React ; sa page v1 se lit en `?ancienne=1`, sur la même plage.
    get my_timesheets_path(ancienne: 1, from: "2026-01-01", to: "2026-03-31")
    assert_select "[data-testid=timesheet-row]", 0
  end

  test "supprimer depuis l'écran d'édition ne renvoie plus sur la page du projet" do
    ts = pointer!

    patch trash_recording_path(ts.recording)
    assert_redirected_to my_timesheets_path
  end

  test "un membre ne met pas à la corbeille les heures d'autrui" do
    ts = pointer!
    @project.project_memberships.find_or_create_by!(user: @other_one)
    sign_in_as @other_one
    post switch_hub_path(@hub)

    patch trash_recording_path(ts.recording)
    assert_response :forbidden
    assert_equal "active", ts.recording.reload.status
  end

  test "l'admin du hub garde le droit de faire le ménage" do
    # `users(:one)` est admin de wallonie : la ligne d'un membre lui reste jetable.
    own = pointer!(user: @other_one)

    patch trash_recording_path(own.recording)
    assert_equal "trashed", own.recording.reload.status
  end

  test "une ligne reprise dans une note de frais ne se supprime plus" do
    ts = pointer!(kilometers: 30)
    ts.update!(mileage_claim: MileageClaim.create!(
      hub: @hub, user: @user, structure: structures(:semisto_asbl),
      period: Date.current.strftime("%Y-%m"), kilometers: 30, sequence_number: 1))

    get my_timesheets_path(ancienne: 1)
    assert_select "[data-testid=timesheet-row-edit]", 1
    assert_select "[data-testid=timesheet-row-delete]", 0

    get edit_timesheet_path(ts.recording, ancienne: 1)
    assert_select "[data-testid=timesheet-delete]", 0
    assert_select "[data-testid=timesheet-delete-locked]", 1

    # Le bouton absent n'est pas la garde : le PATCH forgé est refusé.
    patch trash_recording_path(ts.recording)
    assert_response :forbidden
    assert_equal "active", ts.recording.reload.status
  end

  # ── ISC-1236 (#1242) — les heures hors forfait client ──────────────────────
  #
  # Une case sous « Facturable », non cochée par défaut : le hors-forfait est
  # l'exception qu'on déclare, jamais l'état normal d'une prestation.

  test "la case « hors forfait » est offerte, décochée, sous le segment" do
    get my_timesheets_tray_path
    assert_response :success

    assert_select "[data-testid=tray-timesheet-beyond]", 1
    assert_select "[data-testid=tray-timesheet-beyond][checked]", 0, "décochée par défaut"
    # La bascule de visibilité est CÂBLÉE : la case et les deux radios vivent
    # sous le même contrôleur, qui n'existe qu'une fois pour les trois écrans.
    assert_select "[data-controller~='timesheet-nature'] [data-testid=tray-timesheet-beyond-row]", 1
    assert_select "[data-controller~='timesheet-nature'] [data-testid=tray-timesheet-billable]", 1
  end

  test "le tiroir enregistre une heure facturable hors forfait" do
    assert_difference -> { Timesheet.count }, 1 do
      post my_timesheets_entry_path,
           params: { project_id: @project.id,
                     timesheet: { worked_on: Date.current, hours: "2", billable: "1", beyond_package: "1" } },
           headers: panel_header
    end

    sheet = Timesheet.order(:created_at).last
    assert sheet.beyond_package?
    assert sheet.billable?, "hors forfait RESTE facturable — le drapeau qualifie, il n'exclut pas"
  end

  test "sans la case, une heure facturable reste dans le forfait" do
    post my_timesheets_entry_path,
         params: { project_id: @project.id, timesheet: { worked_on: Date.current, hours: "2", billable: "1" } },
         headers: panel_header

    assert_not Timesheet.order(:created_at).last.beyond_package?
  end

  # La case masquée n'est PAS une garde : sans JS (ou sur un envoi forgé), la
  # valeur cochée arriverait avec un segment Semos. Le serveur ne la lit alors
  # pas — un changement d'avis ne doit pas produire un 422.
  test "le Semos remet la case à faux, côté serveur" do
    assert_difference -> { Timesheet.count }, 1 do
      post my_timesheets_entry_path,
           params: { project_id: @project.id,
                     timesheet: { worked_on: Date.current, hours: "2", billable: "0", beyond_package: "1" } },
           headers: panel_header
    end

    sheet = Timesheet.order(:created_at).last
    assert_not sheet.billable?
    assert_not sheet.beyond_package?
  end

  test "l'édition reflète la valeur enregistrée, la coche et la décoche" do
    ts = pointer!(hours: 2, billable: true)
    ts.update!(beyond_package: true)

    get edit_timesheet_path(ts.recording, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=timesheet-edit-beyond][checked]", 1, "la case reflète l'enregistré"

    patch timesheet_path(ts.recording),
          params: { timesheet: { worked_on: ts.worked_on, hours: "2", billable: "1" } }
    assert_not ts.reload.beyond_package?, "case absente de l'envoi = décochée"

    patch timesheet_path(ts.recording),
          params: { timesheet: { worked_on: ts.worked_on, hours: "2", billable: "1", beyond_package: "1" } }
    assert ts.reload.beyond_package?
  end

  test "passer une ligne hors forfait au Semos la remet dans le rang" do
    ts = pointer!(hours: 2, billable: true)
    ts.update!(beyond_package: true)

    patch timesheet_path(ts.recording),
          params: { timesheet: { worked_on: ts.worked_on, hours: "2", billable: "0", beyond_package: "1" } }
    assert_redirected_to my_timesheets_path

    ts.reload
    assert_not ts.billable?
    assert_not ts.beyond_package?
  end

  # ISC-1240 — la liste « Mes heures » dit la nature en TROIS valeurs.
  test "« Mes heures » distingue le hors forfait du facturable et du Semos" do
    pointer!(hours: 2, billable: true)
    pointer!(hours: 1, billable: true).update!(beyond_package: true)
    pointer!(hours: 4, billable: false)

    get my_timesheets_path(ancienne: 1)
    assert_response :success

    kinds = css_select("[data-testid=timesheet-nature]").map { |n| n.text.strip }
    # Pastilles de la grille façon Airtable (2026-10-24) : mêmes trois valeurs.
    assert_equal %w[benevole facturable hors_forfait].map { |key| I18n.t("ui.mes_heures_natures.#{key}") }.sort, kinds.sort
  end

  # 2026-11-17 (Michael) : la modale dit que les heures des projets de design
  # se pointent dans Terranova, avec un lien qui s'ouvre dans un nouvel onglet.
  test "la modale signale Terranova pour les heures des projets de design" do
    get my_timesheets_tray_path
    assert_response :success

    assert_select "[data-testid=tray-timesheet-terranova-callout]", 1 do
      assert_select "p", text: /projets de design/
      assert_select "a[data-testid=tray-timesheet-terranova-link][href='https://terranova.semisto.org/time_entries'][target=_blank][rel~=noopener]", 1
    end
  end
end
