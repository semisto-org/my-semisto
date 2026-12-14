require "test_helper"

# #1260 (ISC-1305→1311) — L'APERÇU D'UN FICHIER AUDIO OU VIDÉO.
#
# La zone « Aperçu » de `uploads#show` ne connaissait que `image/*` et
# `application/pdf` ; tout le reste tombait sur « Aperçu indisponible », y
# compris une note vocale iPhone (`audio/mp4`) que le navigateur sait lire
# depuis toujours. Ce test épingle les deux branches neuves, les types qu'elles
# couvrent, et surtout **ce que le serveur rend seul** : c'est là que se prouve
# la dégradation sans JavaScript, pas dans un navigateur qui exécute du JS.
class UploadMediaPreviewTest < ActionDispatch::IntegrationTest
  # Les types que la branche doit couvrir — ISC-1305. `audio/mp4` est celui de
  # la note vocale iPhone, le cas d'origine.
  TYPES_AUDIO = %w[audio/mp4 audio/mpeg audio/x-m4a audio/wav audio/ogg audio/webm].freeze
  TYPES_VIDEO = %w[video/mp4 video/quicktime video/webm].freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
  end

  test "un fichier audio rend un lecteur natif, et plus jamais « Aperçu indisponible »" do
    TYPES_AUDIO.each do |type|
      fichier = attach_upload("note.mp3", type)

      get upload_path(fichier, ancienne: 1)
      assert_response :success

      assert_select "[data-testid=upload-preview] audio[data-testid=upload-audio]", 1 do |(lecteur)|
        assert lecteur.attributes.key?("controls"), "#{type} : le lecteur doit porter `controls`"
        assert_equal "metadata", lecteur["preload"], "#{type} : `preload=metadata`"
        assert_equal rails_blob_path(fichier.recordable.file, disposition: "inline"), lecteur["src"],
                     "#{type} : la source est le blob servi en inline"
      end
      assert_select "[data-testid=upload-video]", 0
      assert_no_match(/Aperçu indisponible/, response.body, "#{type} : le refus doit avoir disparu")
    end
  end

  test "un fichier vidéo rend un lecteur vidéo borné en hauteur comme l'image" do
    TYPES_VIDEO.each do |type|
      fichier = attach_upload("note.mp3", type)

      get upload_path(fichier, ancienne: 1)
      assert_response :success

      assert_select "[data-testid=upload-preview] video[data-testid=upload-video]", 1 do |(lecteur)|
        assert lecteur.attributes.key?("controls"), "#{type} : le lecteur doit porter `controls`"
        assert lecteur.attributes.key?("playsinline"), "#{type} : `playsinline` (iOS ne prend pas le plein écran)"
        assert_equal "metadata", lecteur["preload"]
        assert_equal rails_blob_path(fichier.recordable.file, disposition: "inline"), lecteur["src"]
        assert_includes lecteur["class"], "max-h-[32rem]", "#{type} : même plafond de hauteur que l'image"
        assert_includes lecteur["class"], "w-full", "#{type} : largeur fluide"
      end
      assert_select "[data-testid=upload-audio]", 0
      assert_no_match(/Aperçu indisponible/, response.body)
    end
  end

  test "la barre de vitesse porte ses trois taux, en français, un seul par bouton" do
    fichier = attach_upload("note.mp3", "audio/mp4")

    get upload_path(fichier, ancienne: 1)
    assert_response :success

    assert_select "[data-testid=upload-playback-rate]", 1
    assert_select "[data-testid=upload-playback-rate] button[data-playback-rate-target=button]", 3
    %w[×1 ×1,5 ×2].each_with_index do |libelle, i|
      taux = [ "1", "1.5", "2" ][i]
      assert_select "button[data-testid=?][data-rate=?]", "playback-rate-#{taux.tr('.', '-')}", taux, 1,
                    "le bouton #{libelle} porte son taux"
    end
    # La virgule décimale française, pas le point anglais.
    assert_select "button[data-testid=playback-rate-1-5]", text: "×1,5"
    assert_select "[data-testid=upload-playback-rate] button[aria-pressed=true]", 0,
                  "le serveur n'élit aucun bouton : c'est le localStorage qui décide, côté client"
  end

  # ISC-1308 — LA DÉGRADATION SANS JAVASCRIPT, PROUVÉE SUR LE HTML SERVI.
  #
  # Le serveur rend un `<audio controls>` complet : sans JS on écoute le
  # fichier. La barre de vitesse, elle, arrive `hidden` — un rang de boutons
  # inertes vaut moins que pas de boutons — et c'est le contrôleur Stimulus qui
  # la révèle. Le `hidden` est posé sur un conteneur SANS classe d'affichage :
  # une utilitaire `flex` l'emporterait sur la règle `[hidden]` du navigateur.
  test "sans JavaScript, le lecteur natif suffit et la barre de vitesse reste cachée" do
    fichier = attach_upload("note.mp3", "audio/mp4")

    get upload_path(fichier, ancienne: 1)
    assert_response :success

    lecteur = css_select("audio[data-testid=upload-audio]").first
    assert lecteur.attributes.key?("controls"), "le lecteur est pilotable sans une ligne de JS"

    barre = css_select("[data-testid=upload-playback-rate]").first
    assert barre.attributes.key?("hidden"), "la barre de vitesse arrive cachée"
    assert_not_includes barre["class"].to_s.split, "flex",
                        "aucune classe d'affichage sur le porteur de `hidden` — elle annulerait la règle du navigateur"
    assert_select "[data-controller~=playback-rate]", 1, "le contrôleur qui révèle la barre est bien déclaré"
  end

  # ISC-1309 — aucune régression : les types déjà couverts gardent leur rendu,
  # les types non lisibles gardent leur refus, et la ligne « Type » reste brute.
  test "image, PDF et type inconnu gardent exactement leur rendu" do
    image = attach_upload("avatar.png", "image/png")
    get upload_path(image, ancienne: 1)
    assert_select "[data-testid=upload-preview] img", 1
    assert_select "[data-testid=upload-audio]", 0
    assert_select "[data-testid=upload-video]", 0

    pdf = attach_upload("document.pdf", "application/pdf")
    get upload_path(pdf, ancienne: 1)
    assert_select "[data-testid=upload-preview] embed[type='application/pdf']", 1
    assert_select "[data-testid=upload-playback-rate]", 0

    archive = attach_upload("sample.txt", "application/zip")
    get upload_path(archive, ancienne: 1)
    assert_select "[data-testid=upload-preview]", text: /Aperçu indisponible/
    assert_select "[data-testid=upload-audio]", 0
  end

  # Un format audio que le navigateur ne décode pas reste un fichier audio : on
  # rend le lecteur (le navigateur dira lui-même qu'il ne sait pas), on ne
  # convertit rien côté serveur — hors périmètre déclaré de #1260.
  test "un format audio exotique rend le lecteur, sans conversion serveur" do
    caf = attach_upload("note.mp3", "audio/x-caf")
    get upload_path(caf, ancienne: 1)
    assert_select "audio[data-testid=upload-audio]", 1
  end

  test "la ligne « Type » des métadonnées garde le content_type brut" do
    fichier = attach_upload("note.mp3", "audio/mp4")
    get upload_path(fichier, ancienne: 1)
    assert_select "dd", text: "audio/mp4", count: 1
  end

  private

    # `identify: false` : sans lui ActiveStorage renifle le fichier et réécrit le
    # `content_type` demandé — or c'est précisément le `content_type` que ce
    # test fait varier.
    def attach_upload(filename, content_type)
      recording = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                     recordable: Upload.new, title: filename)
      recording.recordable.file.attach(
        io: File.open(Rails.root.join("test/fixtures/files", filename)),
        filename: filename, content_type: content_type, identify: false)
      recording
    end
end
