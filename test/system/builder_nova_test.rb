require "application_system_test_case"

# ISC-1168 (#1185) — LE TRI DE NOVA, AU NAVIGATEUR.
#
# Ce que seul ce banc peut dire : que le tri de Nova se VOIT dans les coulisses
# de la demande (la pastille de doublon), et que NULLE PART dans le fil elle ne
# prend la parole — ni à l'arrivée de la demande, ni quand l'auteur commente
# ensuite. Michael, 2026-10-11 : sur le Builder, Nova n'intervient que si on
# l'appelle. Une retenue ne se prouve pas par un assert sur un objet : elle se
# prouve en regardant la page après.
#
# Nova est BOUCHONNÉE (`NovaBrain.respond` remplacé le temps du test, comme dans
# `meeting_minutes_test.rb`) : aucun appel réseau ne part d'ici.
class BuilderNovaSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:two)
    @user.update!(first_name: "Maëlle", last_name: "Brasseur")
    @projet = Project.builder
    NovaBuilderVoice.ensure_skill!
    @voisine = composer!("Le calendrier saute une semaine sur mobile", triee: true)
    @demande = composer!("Le calendrier saute une semaine")
  end

  # Ce que le modèle écrirait s'il désobéissait : rien de cela ne doit s'afficher.
  ACCUSE = "Merci d'avoir pris le temps de le dire ! Si je comprends bien, une semaine entière " \
           "disparaît de ton calendrier. Sur quel appareil l'as-tu vu ? — Nova".freeze

  test "Nova trie la demande en coulisse et ne prend jamais la parole dans le fil" do
    triager_avec_doublon!

    sign_in_as @user
    visit builder_request_path(@demande)
    assert_selector "[data-testid=builder-request]", wait: ATTENTE_SERVEUR

    # (a) LA PASTILLE « Doublon possible », posée par Nova, visible dans le bloc
    #     des étiquettes — et la demande n'a PAS été fusionnée.
    assert_selector "[data-testid=builder-tags]", text: NovaTools::TAG_DOUBLON
    assert_equal "new", @demande.recordable.reload.status
    # (b) AUCUN MOT DE NOVA sous la demande.
    assert_no_text "Si je comprends bien"
    assert_no_selector "[data-testid=comment-body]"

    screenshot_fullpage("builder-nova-tri")

    # (c) L'AUTEUR COMMENTE : Nova n'est pas convoquée, elle ne répond pas.
    commenter!("C'était sur mon téléphone, hier soir.")
    assert_selector "[data-testid=comment-body]", text: "mon téléphone", wait: ATTENTE_SERVEUR
    assert_equal 0, @demande.comments.where(creator_id: User.nova.id).count,
                 "Nova ne parle pas sur le Builder sans qu'on l'appelle"
  end

  private

  def composer!(titre, triee: false)
    demande = BuilderRequest.new(kind: "bug")
    demande.triaged_at = Time.current if triee
    recording = Recording.compose!(bucket: @projet, creator: @user, recordable: demande, title: titre)
    demande.update!(body: "<div>Vu ce matin depuis le téléphone : la semaine 34 manque.</div>")
    recording
  end

  # Le triage est joué EN RUBY, avec un bouchon qui appelle les vrais outils :
  # c'est le chemin de production (le job), sans le réseau.
  def triager_avec_doublon!
    voisine = @voisine
    avec_nova(->(kwargs) {
      kwargs[:tools].execute("report_duplicates", { "ids" => [ voisine.id ], "reason" => "la même semaine manquante" })
      ACCUSE
    }) { BuilderTriageJob.perform_now(@demande.recordable_id) }
  end

  def avec_nova(reponse)
    original = NovaBrain.method(:respond)
    NovaBrain.define_singleton_method(:respond) do |**kwargs|
      reponse.respond_to?(:call) ? reponse.call(kwargs) : reponse
    end
    yield
  ensure
    NovaBrain.define_singleton_method(:respond, original)
  end

  # Le composeur de commentaires de la spine (même geste que
  # `meeting_mode_test.rb`) : on pose la valeur dans l'éditeur riche puis on
  # soumet — une frappe clavier se perd sous charge, pas une soumission.
  def commenter!(texte)
    assert_selector "[data-testid=comment-form] lexxy-editor .lexxy-editor__content", wait: ATTENTE_SERVEUR
    page.execute_script(%(document.querySelector("[data-testid=comment-form] lexxy-editor").value = "<div>#{texte}</div>"))
    page.execute_script(%(document.querySelector("[data-testid=comment-form]").requestSubmit()))
  end
end
