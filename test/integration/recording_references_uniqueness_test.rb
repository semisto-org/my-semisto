require "test_helper"

# #1374 — LE BLOC DES RÉFÉRENCES CROISÉES NE SE REND QU'UNE FOIS PAR PAGE.
#
# `messages/show` rendait `shared/_recording_references` en clair, PUIS
# `shared/_comment_thread`, qui le rend déjà lui-même (l. 12, dès qu'il reçoit un
# `recording`). Les deux rendus étaient adjacents : le lecteur voyait la même
# liste « Références » deux fois d'affilée. Les deux venaient de la même issue
# #651, posée à deux endroits sans que l'un sache l'autre.
#
# La probe compte, elle ne décrit pas : `assert_select … count: 1` sur le
# `data-testid` du partial (jamais sur un libellé traduit, qui bougerait avec
# l'i18n). Elle couvre le message ET un autre porteur du fil — un document — pour
# prouver que la correction supprime le doublon au lieu de le déplacer, et que le
# bloc est toujours là où il doit être.
class RecordingReferencesUniquenessTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
  end

  test "la page d'un message ne rend le bloc des références qu'une seule fois" do
    cible = compose_message("Compte rendu du chantier de mars", academy: true)
    source = compose_message("Plan de plantation 2026", academy: true)
    RecordingReference.create!(source_recording: source, target_recording: cible)

    get message_path(cible)
    assert_response :success

    # Le message d'échec est le TROISIÈME argument d'`assert_select` : glissé dans
    # le hash de comparaison, il serait silencieusement ignoré.
    assert_select "[data-testid=recording-references]", { count: 1 },
      "la page d'un message doit rendre le bloc des références EXACTEMENT une fois — " \
      "`shared/_comment_thread` le rend déjà, un rendu en clair en plus fait doublon (#1374)"
    # Le bloc n'est pas qu'un conteneur vide : sa ligne et sa phrase de portée
    # viennent avec lui, une fois chacune.
    assert_select "[data-testid=recording-reference]", count: 1
    assert_select "[data-testid=recording-references-scope]", count: 1
    assert_includes response.body, source.title
  end

  # L'AUTRE PORTEUR DU FIL. Si la correction s'était contentée de déplacer le
  # rendu en clair d'une vue à l'autre, ce compte-ci le dirait.
  test "la page d'un document rend elle aussi le bloc des références une seule fois" do
    # Session Academy : la page v1 d'un document d'un projet ordinaire est celle de l'app React (#294), dont
    # le bloc « Référencé dans » est celui de `FilDuRecording.test.tsx` et de `api_fil_gestes_commentaire_test`.
    session = session_academy!(hub: @hub, user: @user)
    coffre = session.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    document = Recording.compose!(bucket: session, creator: @user, parent: coffre,
                                  recordable: Document.new, title: "Plan de gestion")
    document.recordable.update!(body: "<div>corps</div>")
    source = compose_message("Suite du plan de gestion", academy: true)
    RecordingReference.create!(source_recording: source, target_recording: document)

    get document_path(document)
    assert_response :success

    assert_select "[data-testid=recording-references]", count: 1
    assert_select "[data-testid=recording-reference]", count: 1
    assert_includes response.body, source.title
  end

  # Sans référence entrante, le partial ne rend RIEN — un zéro, pas un bloc vide.
  test "un message sans référence entrante ne rend aucun bloc" do
    get message_path(compose_message("Message solitaire", academy: true))
    assert_response :success
    assert_select "[data-testid=recording-references]", count: 0
  end

  private
    # `academy: true` : la page v1 d'un message d'un projet ordinaire est celle de l'app React (#293), la
    # session Academy garde la sienne (c'est elle que ce test compte).
    def compose_message(title, academy: false)
      if academy
        @session ||= session_academy!(hub: @hub, user: @user)
        projet = @session
        tableau = (@tableau_session ||= @session.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording)
      else
        projet = @project
        tableau = @board
      end
      message = Recording.compose!(bucket: projet, creator: @user, parent: tableau,
                                   recordable: Message.new, title: title)
      message.recordable.update!(body: "<div>#{title}</div>")
      message
    end
end
