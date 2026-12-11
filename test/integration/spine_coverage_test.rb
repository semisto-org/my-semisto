require "test_helper"

# ISC-365 — PROBE D'EXHAUSTIVITÉ de la spine sur les pages de détail.
#
# Pourquoi ce fichier existe : les trois recordables de Docs & Files ont vécu des
# semaines sans fil de commentaires, alors qu'ils l'héritaient par construction.
# Personne ne l'avait vu parce que RIEN ne le regardait — chaque vue rendait son
# fil en clair, donc l'oublier ne cassait rien. Le gate de complétude de l'API
# empêche exactement ce genre d'oubli côté API ; voici son pendant côté écran.
#
# Le test itère les recordables qui ont une page de détail et exige le fil. Un type
# qui n'en veut pas doit être inscrit dans EXCEPTIONS **avec sa raison** — c'est le
# seul moyen de sortir de la liste, et ça laisse une trace lisible.
class SpineCoverageTest < ActionDispatch::IntegrationTest
  include EverythingHelper # #651 — `everything_item_path`, la table de deep-link
  # Recordables ayant une page de détail, et la fabrique qui en produit un.
  # La clé est le `recordable_type` ; la valeur, un lambda → [recording, path].
  # Todolist ajoutée en T-k : la page de liste existe et porte son fil.
  # #819 — InboxForward entre dans la probe le jour où sa page cesse de refaire
  # son fil à la main : c'est précisément l'oubli que la probe existe pour
  # attraper, et son exception disait « a déjà son fil » — ce qui était vrai de
  # la lettre et faux de l'esprit (ni abonnés, ni références, ni édition).
  DETAIL_PAGES = %w[Message Todo Todolist Card CardColumn Document Upload CloudLink
                    BuilderRequest InboxForward Retrospective].freeze

  # Types SANS page de détail (ils vivent dans l'écran de leur outil) ou dont
  # l'absence de commentaires est un choix. Chaque entrée porte sa raison.
  EXCEPTIONS = {
    "MessageBoard" => "écran d'outil, pas un élément commentable",
    "Todoset" => "écran d'outil",
    "ScheduleEntry" => "sa page vit dans l'app React (/app/meetings/:id, /app/events/:id) : `GET /schedule_entries/:id` y redirige",
    "CardTable" => "écran d'outil",
    "Vault" => "écran d'outil",
    "Schedule" => "écran d'outil",
    "Campfire" => "le chat EST une conversation ; un fil de commentaires y ferait doublon",
    "Comment" => "un commentaire ne se commente pas",
    # #649 — un GROUPE est un intercalaire nommé dans une liste : il n'a pas de
    # page, et une discussion s'y tiendrait à la place de celle des tâches.
    "TodoGroup" => "intercalaire d'une liste : pas de page à lui, la discussion vit sur les tâches",
    "Questionnaire" => "écran d'outil (les réponses portent leur discussion)",
    "RetrospectiveBoard" => "racine d'outil qui liste les rétrospectives : chacune porte sa discussion",
    "RetroNote" => "post-it d'une rétro : la discussion vit sur la rétrospective",
    # Raison corrigée le 2026-08-01 par le filet inverse ci-dessous : elle disait
    # « rendue dans l'écran Check-ins », or `questions#show` existe bel et bien.
    # Le vrai motif est ailleurs — sur un check-in, la discussion se fait PAR LES
    # RÉPONSES, comme chez Basecamp : on répond, on ne commente pas la question.
    "Question" => "a sa page, mais la discussion s'y fait par les réponses (Answer), pas par des commentaires",
    "Answer" => "commentée via l'écran de la question",
    "SessionFeedback" => "retour de session, écran Academio",
    "Inbox" => "écran d'outil",
    "ParticipantList" => "écran Academio",
    "ParticipantCategory" => "sous-objet d'une liste de participants",
    "TrainingPack" => "sous-objet d'une activité",
    "Participant" => "fiche Academio, pas un recordable commentable aujourd'hui",
    "TrainingDocument" => "document de formation, surface My Semisto",
    "Palette" => "écran Conceptio",
    "PaletteItem" => "ligne de palette",
    "Concept" => "écran Conceptio",
    "Patch" => "élément du canvas Concept, discuté via ses annotations (7b.4-V1 T7)",
    "SketchLayer" => "calque de croquis du canvas Concept, discuté via ses annotations (ISC-602)",
    "PatchItem" => "ligne de composition, lisible sur le canvas",
    "CanvasFeature" => "élément de calque WASPA, lisible sur le canvas",
    "PlantMarker" => "marqueur sur un plan",
    # ISC-931 (#1051, phase 2) — le rattachement d'une photo n'a pas de page à
    # lui : il se lit là où il a du sens, dans la visionneuse de l'album (« ce
    # que montre cette photo ») et sur la fiche de ce qu'il désigne. Il HÉRITE
    # bel et bien le fil de commentaires de la spine — le banc
    # `conceptio_worksite_links_test` le prouve en en posant un — mais aucun
    # écran ne lui consacre de page où le rendre.
    "WorksitePhotoLink" => "rattachement d'une photo : il se lit dans la visionneuse de l'album et sur la fiche de ce qu'il montre",
    "PhaseTransition" => "transition de phase d'un design",
    "Annotation" => "commentaire ancré au plan",
    "DesignVersion" => "version du plan de conception",
    "PlanPublication" => "la carte publique d'un plan : elle se gouverne depuis la timeline des versions de l'éditeur",
    # 7b.4-V1.x T1 — l'amont : ces cinq-là vivent sur la page « Analyse » du
    # design (formulaire à onglets, trame cochable, registres) ; ils héritent le
    # fil de la spine mais n'ont pas de page à eux.
    "SiteAnalysis" => "formulaire de la page Analyse du design",
    "MethodologyItem" => "nœud coché dans la trame méthodologique de la page Analyse",
    "Interview" => "formulaire d'entrevue de la page Analyse",
    "ObservationNote" => "note du registre d'observations de la page Analyse",
    "SoilSample" => "ligne du registre d'échantillons de la page Analyse",
    "Quote" => "devis du design : sa page vit dans l'onglet Devis (T3)",
    "QuoteLine" => "ligne d'un devis, éditée dans son devis",
    "PlantRecord" => "ligne du registre de suivi (T9)",
    "Intervention" => "ligne du journal de suivi (T9)",
    "FollowUpVisit" => "ligne du journal de suivi (T9)",
    "Timesheet" => "ligne d'heures",
    "Contact" => "a déjà son fil dans sa fiche (hors périmètre de cette probe)",
    "HillChartSnapshot" => "a déjà son fil (« Discuss », ISC-142/145)",
    "PlaybookChapter" => "un chapitre du Playbook ne porte pas de fil : on commente ses pages",
    "PlaybookPage" => "a déjà son fil, prouvé par test/integration/playbook_test.rb (commentaire qui prévient les auteurs)"
  }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  # Chaque type couvert par la probe se fabrique ici, avec sa route de détail.
  def detail_page_for(type)
    case type
    when "Message"
      # Les pages v1 de ces types redirigent vers l'app React (`RedirectionReact`), sauf pour une
      # session Academy : c'est là que la probe mesure la page v1 (fil, références, •••).
      session = session_academy!(hub: @hub, user: @user)
      board = session.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
      rec = Recording.compose!(bucket: session, creator: @user, parent: board, recordable: Message.new, title: "M")
      [ rec, message_path(rec) ]
    when "Todo", "Todolist"
      set = @project.install_tool!(kind: "todoset", name: "Tâches", creator: @user).root_recording
      list = Recording.compose!(bucket: @project, creator: @user, parent: set, recordable: Todolist.new, title: "L")
      return [ list, todolist_path(list) ] if type == "Todolist"
      rec = Recording.compose!(bucket: @project, creator: @user, parent: list, recordable: Todo.new, title: "T")
      [ rec, todo_path(rec) ]
    when "Card", "CardColumn"
      session = session_academy!(hub: @hub, user: @user)
      table = session.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
      column = table.children.where(recordable_type: "CardColumn").order(:position).first
      return [ column, card_column_path(column) ] if type == "CardColumn"
      rec = Recording.compose!(bucket: session, creator: @user, parent: column, recordable: Card.new, title: "C")
      [ rec, card_path(rec) ]
    when "ScheduleEntry"
      sched = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
      rec = Recording.compose!(bucket: @project, creator: @user, parent: sched,
                               recordable: ScheduleEntry.new(starts_at: Time.utc(2026, 8, 3, 9)), title: "E")
      [ rec, schedule_entry_path(rec) ]
    when "InboxForward"
      session = session_academy!(hub: @hub, user: @user)
      inbox = session.install_tool!(kind: "inbox", name: "Transferts", creator: @user).root_recording
      rec = Recording.compose!(bucket: session, creator: @user, parent: inbox,
                               recordable: InboxForward.new(from_name: "Client X", from_email: "client@exemple.be",
                                                            subject: "FWD: Devis"),
                               title: "FWD: Devis")
      rec.recordable.update!(body: "<div>le devis</div>")
      [ rec, inbox_forward_path(rec) ]
    when "Retrospective"
      session = session_academy!(hub: @hub, user: @user)
      board = session.install_tool!(kind: "retrospective", name: "Rétro", creator: @user).root_recording
      rec = Retrospective.start!(board, creator: @user, title: "R")
      [ rec, retrospective_path(rec) ]
    when "BuilderRequest"
      # ISC-1136 — la demande vit dans le projet singleton du hub produit, pas
      # dans `@project` : c'est tout l'intérêt de l'exception d'accès, et la
      # probe doit la traverser comme un lecteur ordinaire.
      rec = Recording.compose!(bucket: Project.builder, creator: @user,
                               recordable: BuilderRequest.new(kind: "bug"), title: "Demande")
      rec.recordable.update!(body: "<div>corps</div>")
      [ rec, builder_request_path(rec) ]
    when "Document", "Upload", "CloudLink"
      # La page v1 d'un document, d'un fichier et d'un lien cloud redirige vers l'app React
      # (`RedirectionReact`), sauf pour une session Academy, dont les écrans React sont clés par la
      # session : c'est là que la page v1 (fil, abonnés, •••) reste servie, donc là que la probe la mesure.
      projet = session_academy!(hub: @hub, user: @user, name: "Session de taille")
      vault = projet.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
      case type
      when "Document"
        rec = Recording.compose!(bucket: projet, creator: @user, parent: vault, recordable: Document.new, title: "D")
        rec.recordable.update!(body: "<div>corps</div>")
        [ rec, document_path(rec) ]
      when "Upload"
        upload = Upload.new
        rec = Recording.compose!(bucket: projet, creator: @user, parent: vault, recordable: upload, title: "F")
        upload.file.attach(io: file_fixture("sample.txt").open, filename: "sample.txt", content_type: "text/plain")
        [ rec, upload_path(rec) ]
      else
        rec = Recording.compose!(bucket: projet, creator: @user, parent: vault,
                                 recordable: CloudLink.new(url: "https://exemple.test/x", service: "other"), title: "L")
        [ rec, cloud_link_path(rec) ]
      end
    end
  end

  # La probe est COMPORTEMENTALE, pas structurelle : elle exige qu'un commentaire
  # existant s'affiche et qu'un composeur poste sur ce recording — sans imposer le
  # balisage. C'est délibéré : la fiche carte mêle commentaires et déplacements dans
  # un fil unique (#424), et la fiche to-do a sa propre mise en page. Exiger un
  # partial précis ferait échouer des écrans qui rendent bien un fil ; exiger le
  # comportement attrape exactement ce qui manquait à Docs & Files — rien.
  test "toute page de détail affiche ses commentaires et offre un composeur (ISC-365)" do
    DETAIL_PAGES.each do |type|
      recording, path = detail_page_for(type)
      recording.comment!(creator: @user, body: "<div>Empreinte #{type}</div>")

      get path, params: { ancienne: 1 }
      assert_response :success, "#{type} : la page de détail doit répondre"
      assert_includes response.body, "Empreinte #{type}",
        "#{type} : sa page de détail n'AFFICHE PAS les commentaires du recording — " \
        "il hérite `comment!` de la spine, sa page doit les rendre " \
        "(ou le type entre dans EXCEPTIONS, avec sa raison)"
      # Un composeur qui poste sur les commentaires de CE recording. La substitution
      # `?` consomme l'argument suivant : pas de message possible sur cette ligne.
      assert_select "form[action=?]", "#{path}/comments"
    end
  end

  # ---------------------------------------------------------------------------
  # #651 — LES RÉFÉRENCES CROISÉES, même exigence d'exhaustivité que le fil.
  #
  # Le système existait (ISC-46) mais ne servait qu'aux MESSAGES : la
  # synchronisation vivait dans `messages#create/update`, et le motif ne
  # reconnaissait que `/messages`, `/documents`, `/recordings` — un lien vers une
  # TÂCHE, le cas même que décrit leur `thread--backlinks`, ne créait rien. Cette
  # probe fait à l'écran ce que le gate d'API fait à la surface : elle itère les
  # NEUF pages de détail, pas les deux qu'on avait sous les yeux.

  test "toute page de détail montre ses références entrantes (#651)" do
    DETAIL_PAGES.each do |type|
      recording, path = detail_page_for(type)
      source = message_liant(recording, "Voir #{type}")

      get path, params: { ancienne: 1 }
      assert_response :success, "#{type} : la page de détail doit répondre"
      assert css_select("[data-testid=recording-references]").any?,
        "#{type} : sa page n'affiche PAS ses références entrantes — le système est sur la " \
        "spine, chaque page à fil doit le rendre"
      assert_includes response.body, source.title,
        "#{type} : la référence doit NOMMER l'endroit qui mentionne, pas juste compter"
    end
  end

  test "une référence venant d'un projet INACCESSIBLE ne fuit jamais" do
    recording, path = detail_page_for("Todo")
    # Le LECTEUR doit être un membre ordinaire : un admin de hub voit TOUS les
    # projets, et le test passerait pour une raison qui n'est pas la bonne.
    lecteur = users(:two)
    @project.project_memberships.create!(user: lecteur)
    ferme = Project.create!(hub: @hub, name: "Secret", kind: "circle", creator: @user, access: "invite_only")
    board = ferme.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    espion = Recording.compose!(bucket: ferme, creator: @user, parent: board,
                                recordable: Message.new, title: "Fuite potentielle")
    espion.recordable.update!(body: "<div>cf #{todo_path(recording)}</div>")

    assert RecordingReference.exists?(source_recording: espion, target_recording: recording),
      "la référence EXISTE en base — c'est bien l'AFFICHAGE qui doit la taire"

    sign_in_as lecteur
    post switch_hub_path(@hub)
    get path, params: { ancienne: 1 }
    assert_response :success
    assert_not_includes response.body, "Fuite potentielle",
      "« You only see references from projects you have access to » : le filtrage est en SQL, " \
      "pas une politesse d'affichage"
  end

  test "retirer le lien d'un corps RETIRE la référence" do
    recording, path = detail_page_for("Todo")
    source = message_liant(recording, "Mention passagère")
    assert RecordingReference.exists?(source_recording: source, target_recording: recording)

    source.recordable.update!(body: "<div>plus aucun lien</div>")

    assert_not RecordingReference.exists?(source_recording: source, target_recording: recording),
      "une référence est un FAIT sur l'état actuel du corps, pas une trace de son histoire"
    get path, params: { ancienne: 1 }
    assert_not_includes response.body, "Mention passagère"
  end

  # Un message de CE projet dont le corps pointe le recording visé.
  def message_liant(cible, titre)
    board = @project.tools.find_by(kind: "message_board")&.root_recording ||
            @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    source = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                recordable: Message.new, title: titre)
    source.recordable.update!(body: "<div>cf <a href=\"#{everything_item_path(cible)}\">là</a></div>")
    source
  end

  # Le garde-fou du garde-fou : si un recordable apparaît sans être ni couvert ni
  # déclaré en exception, la probe le dit. C'est ce qui empêche un futur outil de
  # se glisser dans la spine sans qu'on décide s'il porte un fil.
  test "chaque recordable est soit couvert par la probe, soit une exception motivée" do
    classified = DETAIL_PAGES + EXCEPTIONS.keys
    missing = Recording::RECORDABLE_TYPES - classified
    assert_empty missing,
      "recordable(s) non classé(s) : #{missing.join(', ')}. Ajoute-les à DETAIL_PAGES " \
      "(ils portent un fil) ou à EXCEPTIONS avec la raison."
    # Et l'inverse : pas d'exception fantôme pour un type qui n'existe plus.
    stale = classified - Recording::RECORDABLE_TYPES
    assert_empty stale, "classement obsolète : #{stale.join(', ')}"
    # Chaque exception dit POURQUOI.
    EXCEPTIONS.each { |type, reason| assert reason.present?, "#{type} : exception sans raison" }
  end

  test "on peut réellement commenter un document, un fichier et un lien cloud (ISC-365)" do
    %w[Document Upload CloudLink].each do |type|
      recording, path = detail_page_for(type)
      assert_difference -> { recording.comments.count }, 1, "#{type} : le commentaire doit être créé" do
        post "#{path}/comments", params: { comment: { body: "<div>Bien vu sur #{type}</div>" } }
      end
      assert_redirected_to path
      follow_redirect!
      assert_includes response.body, "Bien vu sur #{type}"
    end
  end

  test "les trois pages Docs & Files portent le ••• et le bloc d'abonnement (ISC-160)" do
    %w[Document Upload CloudLink].each do |type|
      recording, path = detail_page_for(type)
      get path, params: { ancienne: 1 }
      assert_response :success
      assert_select "[data-testid=subscribers-bar]", 1, "#{type} : bloc d'abonnement absent"
      assert_select "[data-testid=subscribe-toggle]", 1
      assert_select "[data-testid=overflow-panel]", { minimum: 1 }, "#{type} : ••• absent"
      # Les entrées héritées, chacune sur son mécanisme partagé.
      assert_select "[data-testid=copy-link] input[data-clipboard-target=source]"
      assert_select "[data-testid=change-log]"
      assert_select "[data-testid=notified]"
      assert_select "form[action=?]", archive_recording_path(recording)
      assert_select "form[action=?]", trash_recording_path(recording)
    end
  end

  # FILET INVERSE. Une exception peut devenir FAUSSE sans que rien ne bouge : c'est
  # arrivé à l'événement, classé « modale ; sa discussion vit sur son Document lié »
  # jusqu'à ce qu'il reçoive sa page pleine et son propre fil (#476/#449) — la
  # raison a survécu au changement qui l'invalidait, et la probe a continué de
  # passer en l'excusant.
  #
  # Une raison qui dit « ce type n'a pas de page à lui » doit donc être confrontée
  # au routeur, seul juge de la question.
  test "aucune exception ne prétend l'absence d'une page qui existe" do
    sans_page = /modale|pas de page|rendue dans l'écran|écran d'outil/i
    show_controllers = Rails.application.routes.routes.filter_map do |r|
      next unless r.verb == "GET" && r.defaults[:action] == "show"
      next unless r.path.spec.to_s.end_with?("/:id(.:format)")
      r.defaults[:controller]
    end.to_set

    menteuses = EXCEPTIONS.select do |type, reason|
      reason.match?(sans_page) && show_controllers.include?(type.underscore.pluralize) &&
        !%w[MessageBoard Todoset CardTable Vault Schedule Campfire Questionnaire
            Inbox ParticipantList Palette Plan].include?(type)
    end

    assert_empty menteuses.keys,
      "ces types ont bel et bien une page GET dédiée, leur raison est périmée : " \
      "#{menteuses.map { |t, r| "#{t} (« #{r} »)" }.join(', ')}"
  end
end
