require "application_system_test_case"

# Docs & Files (ISC-1293/1295/1300/1304, #1259) — LA PAGE D'UN FICHIER AUDIO,
# dans un vrai navigateur.
#
# Ce que seul ce banc peut prouver : que la pastille passe de « en attente » à
# « voir le document » SANS RECHARGEMENT — c'est-à-dire que la diffusion Turbo
# arrive vraiment, et que l'affordance qui la suit (la frame chargée par
# utilisateur) se recharge avec elle. Un test d'intégration ne verrait que deux
# rendus séparés, jamais la transition.
class UploadTranscriptionTest < ApplicationSystemTestCase
  setup do
    # Un compte NEUF, membre d'UN SEUL hub. `users(:one)` est membre des deux
    # hubs des fixtures et l'ordre de ses adhésions dépend d'identifiants
    # hachés : le décor atterrissait en Wallonie pendant que la session tombait
    # en Catalogne, et la page du fichier répondait 404. Un banc système ne peut
    # pas poser le hub par `switch_hub_path` (il n'a pas de `post`) — on lève
    # donc l'ambiguïté à la source.
    @hub = hubs(:wallonie)
    @user = User.create!(first_name: "Aline", last_name: "Vasquez",
                         email_address: "aline-#{SecureRandom.hex(4)}@example.com",
                         password: "password", kind: "human")
    @hub.memberships.create!(user: @user, role: "admin")
    @project = Project.create!(hub: @hub, name: "Chantier nord", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    @audio = deposer("voice-note.webm")
    @image = deposer("avatar.png")
    sign_in_as @user
  end

  test "l'action est là sur un fichier audio, absente sur une image, et au-dessus de l'édition" do
    visit upload_path(@audio, ancienne: 1)
    assert_selector "[data-testid=upload-transcribe]", text: "Transcrire ce fichier audio"

    # AU-DESSUS de « Renommer ou annoter ce fichier » — la demande de Michael
    # porte sur la place, pas seulement sur la présence.
    haut_action = page.evaluate_script(
      "document.querySelector('[data-testid=upload-transcribe]').getBoundingClientRect().top")
    haut_edition = page.evaluate_script(
      "document.querySelector('[data-testid=upload-edit]').getBoundingClientRect().top")
    assert haut_action < haut_edition, "l'action se lit avant le bloc d'édition"

    visit upload_path(@image, ancienne: 1)
    assert_no_selector "[data-testid=upload-transcription]"
  end

  test "le clic pose la pastille d'attente, puis la transcription prête arrive SANS rechargement" do
    visit upload_path(@audio, ancienne: 1)
    js_click "[data-testid=upload-transcribe]"

    assert_selector "[data-testid=upload-transcript-status]", text: "en attente de transcription"
    assert_selector "[data-testid=upload-transcribe-disabled]"
    assert_no_selector "[data-testid=upload-transcribe]"
    screenshot_responsive("upload-transcription-pending")

    # Le serveur finit son travail pendant que la page est ouverte. Rien n'est
    # rechargé : c'est la diffusion record-level qui doit faire le reste.
    transcription = @audio.recordable.transcriptions.reload.sole
    transcription.mark_ready!(lines: [ { "speaker" => "s0", "text" => "On attaque la parcelle sud." },
                                       { "speaker" => "s1", "text" => "Le devis est arrivé." } ])

    assert_selector "[data-testid=upload-transcript-document]", text: "Transcription : voir le document"
    assert_selector "[data-testid=upload-retranscribe]"
    screenshot_responsive("upload-transcription-ready")

    # Et le lien mène bien au document produit, avec ses voix préfixées.
    find("[data-testid=upload-transcript-document]").click
    assert_text "Transcrit automatiquement depuis"
    assert_text "Voix 1 :"
    assert_text "Voix 2 :"
  end

  test "à 390 px, la pastille et l'action restent lisibles sans défilement horizontal" do
    UploadTranscription.lancer!(upload: @audio.recordable, by: @user)
      .mark_ready!(lines: [ { "speaker" => "s0", "text" => "Note pour demain." } ])

    visit upload_path(@audio, ancienne: 1)
    assert_selector "[data-testid=upload-transcript-document]"

    en_mobile do |largeur|
      assert_equal 390, largeur
      assert_selector "[data-testid=upload-transcript-document]"
      assert_selector "[data-testid=upload-retranscribe]"
      assert_equal 0, page.evaluate_script("window.scrollX"),
                   "aucun défilement horizontal à 390 px"
      debordement = page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth + 1")
      assert debordement, "la page ne déborde pas latéralement"
    end
  end

  private

    def deposer(filename)
      recording = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                     recordable: Upload.new, title: filename)
      recording.recordable.file.attach(
        io: File.open(Rails.root.join("test/fixtures/files", filename)), filename: filename)
      recording
    end
end
