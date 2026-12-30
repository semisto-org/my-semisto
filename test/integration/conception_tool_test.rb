require "test_helper"

# Epic #1014, Phase 1 (ISC-843/844/845) — « Conception » est un outil DU PROJET.
#
# Ce que ce fichier éprouve, et pourquoi il existe : jusqu'ici, tout ce qui touche
# à la conception d'un jardin passait par la lentille Conceptio, derrière le grant
# du même nom. Un étudiant du cursus, invité à son exercice, était membre du projet
# et ne pouvait pourtant rien y faire. Décision Michael du 2026-09-01 : **l'accès à
# la conception, c'est l'appartenance au projet, et les droits sont les mêmes pour
# tous les membres.** Le grant ne gouverne plus que la lentille de coordination.
class ConceptionToolTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @designer = users(:one)
    Membership.find_or_create_by!(user: @designer, hub: @hub).update!(role: "admin")

    # L'étudiante : membre du hub, membre de SON projet, AUCUN grant conceptio.
    @etudiante = User.create!(email_address: "etudiante-1014@terranova.test",
                              password: "password-etudiante-1014", full_name: "Étudiante")
    Membership.create!(user: @etudiante, hub: @hub, role: "member")
    assert_not InterfaceGrant.exists?(user: @etudiante, hub: @hub, interface: "conceptio")

    @design = Project.create!(hub: @hub, name: "Exercice du cursus", kind: "design",
                              creator: @designer, access: "invite_only")
    @design.project_memberships.create!(user: @etudiante)

    sign_in_as @etudiante
    post switch_hub_path(@hub)
  end

  # ── ISC-843 : la page de l'outil porte toute la fiche ─────────────────────
  test "la page de l'outil porte phase, chiffres, porteurs, activité et champs" do
    get project_conception_path(@design)
    assert_redirected_to concept_path(@design.reload.tools.find_by(kind: "plan").root_recording)
    follow_redirect!

    assert_response :success
    %w[design-phase-badge lifecycle phase-form phase-submit design-activity holders
       palette-count plan-count hours-total plants-total surface-form
       open-editor open-analysis open-quotes open-photos open-followup open-plan-pdf].each do |testid|
      assert_select "[data-testid=#{testid}]", { minimum: 1 }, "#{testid} manque sur la page de l'outil"
    end
  end

  # La racine de l'outil se pose À LA DEMANDE : un design importé du legacy n'a
  # pas forcément d'outil `plan`, et un lien ne peut pas inventer son id.
  test "la porte de l'outil pose sa racine si elle manque" do
    assert_nil @design.tools.find_by(kind: "plan")

    assert_difference -> { @design.tools.where(kind: "plan").count }, 1 do
      get project_conception_path(@design)
    end
    assert_equal "Concept", @design.tools.find_by(kind: "plan").root_recording.recordable_type
  end

  # ── ISC-844 : les gestes, par un membre SANS grant ────────────────────────
  test "un membre sans grant passe une phase" do
    assert_difference -> { PhaseTransition.count }, 1 do
      post project_phase_transitions_path(@design),
           params: { phase_transition: { to_phase: "offer", note: "Devis à chiffrer" } }
    end
    assert_redirected_to project_conception_path(@design)
    assert_equal "offer", @design.reload.design_phase
  end

  test "un membre sans grant désigne et retire un porteur" do
    contact = @hub.contacts.create!(first_name: "Camille", last_name: "Dupont")

    assert_difference -> { ProjectHolder.count }, 1 do
      post project_holders_path(@design), params: { contact_id: contact.id }
    end
    assert_redirected_to project_conception_path(@design)

    holder = @design.project_holders.last
    assert_difference -> { ProjectHolder.count }, -1 do
      delete project_holder_path(@design, holder)
    end
  end

  # ── #1174 : le porteur se CHERCHE, il ne se déroule plus ──────────────────
  #
  # Le CRM du hub compte des centaines de fiches, et beaucoup portent leurs champs
  # à l'envers (« GIRARDIN Arnaud » : le nom dans `first_name`). Deux vérités ici :
  # la recherche trouve par n'importe lequel des quatre champs, et la porte du
  # typeahead n'est pas plus large que celle de l'écran.
  test "le typeahead trouve un contact par prénom, nom, organisation ou e-mail" do
    @hub.contacts.create!(first_name: "Camille", last_name: "Dupont", email: "camille@exemple.be")
    @hub.contacts.create!(kind: "organisation", organisation_name: "Pépinière du Ry")

    %w[Camil dupon Pépin exemple.be].each do |keystroke|
      get candidates_project_holders_path(@design), params: { q: keystroke }
      assert_response :success
      labels = JSON.parse(response.body)["contacts"].map { |c| c["label"] }
      assert_equal 1, labels.size, "« #{keystroke} » aurait dû trouver exactement un contact"
    end
  end

  # Sous deux lettres, on ne renvoie RIEN : une requête par frappe sur un CRM de
  # plusieurs centaines de fiches, c'est la liste entière à chaque touche.
  test "le typeahead se tait sous deux lettres" do
    @hub.contacts.create!(first_name: "Camille", last_name: "Dupont")

    get candidates_project_holders_path(@design), params: { q: "C" }
    assert_response :success
    assert_empty JSON.parse(response.body)["contacts"]
  end

  # Un porteur déjà désigné ne peut pas l'être deux fois : il sort des candidats,
  # comme il sortait déjà du <select>.
  test "le typeahead exclut les porteurs déjà désignés" do
    contact = @hub.contacts.create!(first_name: "Camille", last_name: "Dupont")
    post project_holders_path(@design), params: { contact_id: contact.id }

    get candidates_project_holders_path(@design), params: { q: "Camille" }
    assert_empty JSON.parse(response.body)["contacts"]
  end

  # LA GARDE. Le typeahead lit le CRM du hub : il doit tomber exactement là où
  # tombe la page. Sur un projet qui n'existe pas pour moi, 404 — jamais une liste.
  test "le typeahead tombe en 404 sur un projet qui n'est pas le mien" do
    other = Project.create!(hub: @hub, name: "Jardin d'un autre", kind: "design",
                            creator: @designer, access: "invite_only")
    @hub.contacts.create!(first_name: "Camille", last_name: "Dupont")

    get candidates_project_holders_path(other), params: { q: "Camille" }
    assert_response :not_found
  end

  # L'ORDRE EST CELUI DE CE QU'ON LIT. Une fiche importée à l'envers (le nom dans
  # `first_name`) se rangeait sous son PRÉNOM, au milieu d'une liste rendue en
  # « prénom nom » : l'ordre affiché n'avait alors aucun sens.
  test "les candidats du repli sans JS sont triés sur le nom affiché" do
    @hub.contacts.create!(first_name: "GIRARDIN", last_name: "Arnaud")   # fiche à l'envers
    @hub.contacts.create!(first_name: "Bernard", last_name: "Dewalle")
    @hub.contacts.create!(first_name: "Alice", last_name: "Martin")

    get project_conception_path(@design)
    follow_redirect!
    rendered = css_select("[data-testid=holder-select] option").map(&:text).reject(&:blank?)
    assert_equal [ "Alice MARTIN", "Bernard DEWALLE", "GIRARDIN ARNAUD" ], rendered # #1176 (ISC-1104)
  end

  # ── ISC-846 (Phase 2) : l'analyse est une sous-page DE L'OUTIL ────────────
  #
  # Elle vivait dans la lentille (`/conceptio/designs/:id/analysis`), donc dans
  # un autre shell : un designer qui passait de l'équipe du projet à l'analyse
  # de son terrain changeait d'Accueil et perdait la barre du bas. Elle rend
  # désormais dans Projecto, sous le fil « Projet › Conception › Analyse »
  # (#1050, ISC-925), et la porte `open-analysis` de la page de l'outil y mène.
  test "la porte open-analysis de l'outil mène à l'analyse du projet" do
    get project_conception_path(@design)
    follow_redirect!

    assert_select "[data-testid=open-analysis][href=?]", project_analysis_path(@design)
  end

  test "un membre sans grant ouvre l'analyse et ses cinq onglets dans le shell Projecto" do
    get project_analysis_path(@design)
    assert_response :success

    # Le shell : la barre permanente de Projecto et le fil qui remonte au projet
    # puis à la page de l'outil — jamais la lentille.
    assert_select "[data-testid=perma-toolbar]", 1
    links = css_select("[data-testid=perma-crumbs] a")
    assert_equal project_path(@design), links.first["href"],
      "le premier maillon du fil est le PROJET, pas Design Labs"

    assert_select "[data-testid=analysis-tabs]", 1
    %w[site methodology interview observations soil].each do |tab|
      assert_select "[data-testid=analysis-tab-#{tab}][href=?]",
                    project_analysis_path(@design, tab: tab), { count: 1 },
                    "l'onglet #{tab} manque ou pointe encore la lentille"
    end
  end

  test "un membre sans grant écrit les cinq registres de l'analyse" do
    get project_analysis_path(@design)                     # pose l'analyse de site
    get project_analysis_path(@design, tab: "interview")   # pose l'entrevue

    patch project_site_analysis_path(@design),
          params: { section: "climate", field: "rain", value: "820 mm/an" }, as: :json
    assert_response :success
    assert_equal "820 mm/an",
                 @design.recordings.active.where(recordable_type: "SiteAnalysis").first.recordable.field("climate", "rain")

    patch project_interview_path(@design), params: { notes: "Veut des petits fruits." }, as: :json
    assert_response :success

    assert_difference -> { MethodologyItem.count }, 1 do
      post project_methodology_items_path(@design), params: { node_key: DesignMethodology.flat_node_keys.first }
    end
    assert_difference -> { ObservationNote.count }, 1 do
      post project_observation_notes_path(@design), params: { body: "Sol tassé au nord." }
    end
    assert_difference -> { SoilSample.count }, 1 do
      post project_soil_samples_path(@design), params: { location_label: "Haut du pré", depth_cm: "30" }
    end
  end

  # ── ISC-847 (Phase 3) : l'aval est sous l'outil, lui aussi ───────────────
  #
  # Devis, photos de chantier, suivi de vie, plan PDF et exports tableur
  # vivaient dans la lentille, derrière le grant et dans un autre shell. Ils
  # rendent désormais dans Projecto, sous le même fil « Projet › Conception ›
  # … », et les quatre portes de la page de l'outil y mènent.
  test "les portes devis, photos, suivi et plan PDF de l'outil mènent au projet" do
    get project_conception_path(@design)
    follow_redirect!

    assert_select "[data-testid=open-quotes][href=?]", project_quotes_path(@design)
    assert_select "[data-testid=open-photos][href=?]", project_worksite_photos_path(@design)
    assert_select "[data-testid=open-followup][href=?]", project_follow_up_path(@design)
    assert_select "[data-testid=open-plan-pdf][href=?]", project_plan_pdf_path(@design)
  end

  test "un membre sans grant ouvre les devis et le suivi dans le shell Projecto" do
    [ project_quotes_path(@design), project_follow_up_path(@design) ].each do |path|
      get path
      assert_response :success

      assert_select "[data-testid=perma-toolbar]", 1
      links = css_select("[data-testid=perma-crumbs] a")
      assert_equal project_path(@design), links.first["href"],
        "le premier maillon du fil est le PROJET, pas Design Labs (#{path})"
    end
  end

  # LE PARCOURS ENTIER D'UN DEVIS, PAR UN MEMBRE SANS GRANT : créer, ajouter une
  # ligne, envoyer, verser une nouvelle version. C'est la promesse d'ISC-844
  # appliquée à l'écran le plus « métier » de l'outil.
  test "un membre sans grant mène un devis de bout en bout" do
    assert_difference -> { Quote.count }, 1 do
      post project_quotes_path(@design), params: { title: "Devis jardin-forêt", vat_rate: "21" }
    end
    quote = @design.recordings.active.where(recordable_type: "Quote").order(:id).last
    assert_redirected_to project_quote_path(@design, quote)

    get project_quote_path(@design, quote)
    assert_response :success

    assert_difference -> { QuoteLine.count }, 1 do
      post project_quote_lines_path(@design, quote),
           params: { description: "Plantation", quantity: "3", unit: "jour", unit_price: "450" }
    end

    patch project_quote_path(@design, quote), params: { transition: "send" }
    assert_equal "sent", quote.recordable.reload.status

    assert_difference -> { Quote.count }, 1 do
      post new_version_project_quote_path(@design, quote)
    end
  end

  test "un membre sans grant écrit le suivi de vie" do
    assert_difference -> { FollowUpVisit.count }, 1 do
      post project_follow_up_entries_path(@design), params: { entry: "visit", kind: "seasonal", notes: "Tout reprend." }
    end
    assert_redirected_to project_follow_up_path(@design)

    patch project_follow_up_path(@design), params: { design_planted_on: "2026-03-01" }
    assert_equal Date.parse("2026-03-01"), @design.reload.design_planted_on
  end

  test "un membre sans grant rattache l'album de chantier et tire les exports" do
    get project_conception_path(@design) # pose la scène, que les photos exigent
    patch project_worksite_photos_path(@design), params: {}
    assert_redirected_to project_worksite_photos_path(@design)

    get project_palette_export_path(@design, format: :csv)
    assert_response :success
    get project_planting_export_path(@design, format: :csv)
    assert_response :success
  end

  test "un membre sans grant écrit les champs du design" do
    patch project_design_path(@design), params: { project: { design_area_m2: "1250.5" } }
    assert_redirected_to project_conception_path(@design)
    assert_equal 1250.5, @design.reload.design_area_m2.to_f
  end

  # La lentille, elle, RESTE gardée par le grant : l'outil s'ouvre, la vue de
  # coordination non. C'est exactement la décision du 2026-09-01.
  test "la lentille reste refusée à qui n'a pas le grant" do
    get conceptio_designs_path
    assert_response :redirect
  end

  # ── ISC-844 : les refus ───────────────────────────────────────────────────
  test "un non-membre d'un invite_only tombe en 404" do
    intruder = User.create!(email_address: "intrus-1014@terranova.test",
                          password: "password-intrus-1014", full_name: "Intrus")
    Membership.create!(user: intruder, hub: @hub, role: "member")

    sign_in_as intruder
    post switch_hub_path(@hub)

    get project_conception_path(@design)
    assert_response :not_found
    post project_phase_transitions_path(@design), params: { phase_transition: { to_phase: "offer" } }
    assert_response :not_found
    patch project_design_path(@design), params: { project: { design_area_m2: "1" } }
    assert_response :not_found
    assert_nil @design.reload.design_area_m2

    # ISC-846 — l'analyse et ses écritures tombent au même endroit : 404, jamais
    # un refus qui confirmerait que le design existe.
    get project_analysis_path(@design)
    assert_response :not_found
    assert_no_difference -> { ObservationNote.count } do
      post project_observation_notes_path(@design), params: { body: "Intrusion" }
    end
    assert_response :not_found

    # ISC-847 — et l'aval aussi : lecture comme écriture, le même 404.
    get project_quotes_path(@design)
    assert_response :not_found
    get project_follow_up_path(@design)
    assert_response :not_found
    get project_worksite_photos_path(@design)
    assert_response :not_found
    get project_plan_pdf_path(@design)
    assert_response :not_found
    get project_palette_export_path(@design, format: :csv)
    assert_response :not_found
    assert_no_difference -> { Quote.count } do
      post project_quotes_path(@design), params: { title: "Intrusion", vat_rate: "21" }
    end
    assert_response :not_found
  end

  test "un design d'un autre hub tombe en 404" do
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Secret", kind: "design",
                               creator: users(:two), access: "all_access")

    get project_conception_path(elsewhere)
    assert_response :not_found
    post project_phase_transitions_path(elsewhere), params: { phase_transition: { to_phase: "offer" } }
    assert_response :not_found
    get project_analysis_path(elsewhere)
    assert_response :not_found
    patch project_site_analysis_path(elsewhere), params: { section: "climate", field: "rain", value: "x" }
    assert_response :not_found
    # ISC-847 — l'aval ne fuit pas davantage entre hubs, y compris sur un projet
    # `all_access` : c'est le HUB qui borne, avant toute question d'accès.
    get project_quotes_path(elsewhere)
    assert_response :not_found
    get project_follow_up_path(elsewhere)
    assert_response :not_found
    get project_plan_pdf_path(elsewhere)
    assert_response :not_found
  end

  # ── ISC-503 : le rôle de session Lecteur tient toujours ───────────────────
  test "le rôle Lecteur refuse les mutations de l'outil" do
    # ISC-848 — la bascule de rôle ne demande plus le grant : elle vit sous
    # `/conception/…`, gardée par le projet (`conceptio_project_governed_test`
    # le prouve pour un membre sans aucun grant). On la pose ici sans grant.
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }

    assert_no_difference -> { PhaseTransition.count } do
      post project_phase_transitions_path(@design), params: { phase_transition: { to_phase: "offer" } }
    end
    patch project_design_path(@design), params: { project: { design_area_m2: "42" } }
    assert_nil @design.reload.design_area_m2

    # ISC-846 — l'analyse suit la même règle : le Lecteur LIT sa page et n'écrit
    # aucun de ses cinq registres.
    get project_analysis_path(@design)
    assert_response :success
    assert_no_difference -> { SoilSample.count } do
      post project_soil_samples_path(@design), params: { location_label: "Interdit" }
    end
    assert_equal I18n.t("conceptio.editor.roles.read_only"), flash[:alert]

    # ISC-847 — et l'aval : le Lecteur LIT les devis et le suivi, il n'y écrit
    # rien. Le refus est celui du RÔLE (un message), pas celui de l'accès (404).
    get project_quotes_path(@design)
    assert_response :success
    assert_no_difference -> { Quote.count } do
      post project_quotes_path(@design), params: { title: "Interdit", vat_rate: "21" }
    end
    assert_equal I18n.t("conceptio.editor.roles.read_only"), flash[:alert]

    get project_follow_up_path(@design)
    assert_response :success
    assert_no_difference -> { FollowUpVisit.count } do
      post project_follow_up_entries_path(@design), params: { entry: "visit", kind: "seasonal" }
    end
    assert_equal I18n.t("conceptio.editor.roles.read_only"), flash[:alert]
  end
end
