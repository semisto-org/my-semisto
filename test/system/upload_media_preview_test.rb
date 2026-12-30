require "application_system_test_case"

# #1260 (ISC-1307/1308/1310) — LA BARRE DE VITESSE, dans un vrai navigateur.
#
# Ce que le test d'intégration ne peut pas dire : que le contrôleur Stimulus
# démarre, que `playbackRate` bouge vraiment sur l'élément média, que le clic ne
# rompt pas le flux, et que le choix survit au rechargement — c'est-à-dire tout
# ce qui fait la valeur de la feature.
class UploadMediaPreviewTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    @note = attach_upload("note.mp3", "audio/mpeg")
  end

  test "le lecteur audio s'affiche, la barre de vitesse apparaît et pose la vitesse sur le média" do
    sign_in_as @user
    ouvrir_le_lecteur @note

    assert_selector "[data-testid=upload-audio]"

    # Au repos : ×1, un seul bouton enfoncé.
    assert_selector "[data-testid=playback-rate-1][aria-pressed=true]"
    assert_equal 1, boutons_enfonces
    assert_in_delta 1.0, vitesse_du_media, 0.001

    find("[data-testid=playback-rate-1-5]").click
    assert_selector "[data-testid=playback-rate-1-5][aria-pressed=true]", wait: ATTENTE_SERVEUR
    assert_equal 1, boutons_enfonces, "un seul taux actif à la fois"
    assert_in_delta 1.5, vitesse_du_media, 0.001
    # La capture jointe à la PR se prend ICI : un taux choisi se voit mieux
    # qu'un taux par défaut.
    screenshot_responsive "1260-lecteur-audio"

    find("[data-testid=playback-rate-2]").click
    assert_selector "[data-testid=playback-rate-2][aria-pressed=true]", wait: ATTENTE_SERVEUR
    assert_in_delta 2.0, vitesse_du_media, 0.001

    find("[data-testid=playback-rate-1]").click
    assert_selector "[data-testid=playback-rate-1][aria-pressed=true]", wait: ATTENTE_SERVEUR
    assert_in_delta 1.0, vitesse_du_media, 0.001
  end

  # ISC-1307 — « SANS INTERROMPRE LA LECTURE », prouvé par ce qui NE se produit
  # pas. Chrome headless refuse net `play()` — « the user didn't interact with
  # the document first », y compris sur un média `muted` et après un vrai clic
  # Capybara (mesuré : NotAllowedError) : le son ne peut pas jouer sur ce banc.
  # Ce qu'on peut prouver, et qui est le vrai contrat, c'est que le clic ne
  # TOUCHE PAS au flux : aucun `pause`, aucun `loadstart`, aucun `emptied`,
  # aucun `seeking`, et un `currentTime` inchangé. Une implémentation qui
  # rechargerait la source pour changer d'allure — la faute qu'on veut interdire
  # — allumerait `loadstart` et remettrait la position à zéro.
  test "changer de vitesse ne touche pas au flux du média" do
    sign_in_as @user
    ouvrir_le_lecteur @note

    # On pose une position, ET ON ATTEND QUE LE SEEK SOIT RETOMBÉ avant de
    # brancher les écouteurs — `currentTime =` déclenche son propre `seeking`,
    # livré à la tâche suivante : branché dans le même script, on compterait
    # notre propre geste comme une rupture du clic.
    page.execute_script(
      "document.querySelector('[data-testid=\"upload-audio\"]').currentTime = 0.4")
    attendre_le_calme_du_media
    assert_in_delta 0.4, position_du_media, 0.001

    page.execute_script(<<~JS)
      const media = document.querySelector('[data-testid="upload-audio"]')
      window.__evenements = []
      ;["pause", "loadstart", "emptied", "seeking", "abort"].forEach((nom) => {
        media.addEventListener(nom, () => window.__evenements.push(nom))
      })
    JS

    find("[data-testid=playback-rate-2]").click
    assert_selector "[data-testid=playback-rate-2][aria-pressed=true]", wait: ATTENTE_SERVEUR
    assert_in_delta 2.0, vitesse_du_media, 0.001

    assert_equal [], page.evaluate_script("window.__evenements"),
                 "le changement de vitesse ne doit déclencher aucun événement de rupture"
    assert_in_delta 0.4, position_du_media, 0.001, "la position de lecture ne bouge pas"
  end

  # ISC-1308 — UNE SEULE CLÉ POUR TOUTE L'APP : la vitesse choisie sur un
  # fichier vaut pour le suivant, et survit au rechargement.
  test "la vitesse est mémorisée pour toute l'app, pas par fichier" do
    other = attach_upload("note.mp3", "audio/mp4", titre: "note-2.m4a")

    sign_in_as @user
    ouvrir_le_lecteur @note
    find("[data-testid=playback-rate-1-5]").click
    assert_in_delta 1.5, vitesse_du_media, 0.001

    # Rechargement de la MÊME page.
    visit upload_path(@note, ancienne: 1)
    assert_selector "[data-testid=playback-rate-1-5][aria-pressed=true]", wait: ATTENTE_SERVEUR
    assert_in_delta 1.5, vitesse_du_media, 0.001

    # Un AUTRE fichier : même vitesse, sans recliquer.
    visit upload_path(other, ancienne: 1)
    assert_selector "[data-testid=playback-rate-1-5][aria-pressed=true]", wait: ATTENTE_SERVEUR
    assert_in_delta 1.5, vitesse_du_media, 0.001

    # Une seule clé en magasin, et c'est celle de l'app.
    keys = page.evaluate_script("Object.keys(window.localStorage).filter((k) => k.includes('playback'))")
    assert_equal [ "terranova:playback-rate" ], keys
  end

  # ISC-1310 — 390 px : le lecteur prend la largeur sans déborder, et les trois
  # taux tiennent sur une seule ligne.
  #
  # LA PAGE, ELLE, DÉBORDE DE 11 px — et ce n'est pas le lecteur. Mesuré sur la
  # page d'un fichier IMAGE, que #1260 ne touche pas : `scrollWidth` 401 pour un
  # `clientWidth` de 390, les coupables étant les tiroirs de la My Bar
  # (`tray-panel-timesheets`, `my-bar-pings`), dont le panneau `absolute
  # inset-x-0` se cale hors écran faute de parent positionné sous le palier
  # `sm:`. Défaut préexistant, global au shell, hors périmètre de ce ticket :
  # l'oracle porte donc sur la ZONE D'APERÇU, qui est ce que cette PR livre.
  test "à 390 px le lecteur et sa barre tiennent dans l'écran" do
    sign_in_as @user
    ouvrir_le_lecteur @note

    en_mobile do |width|
      assert_equal 390, width, "l'émulation CDP a bien pris (resize_window, lui, ment)"
      assert_selector "[data-testid=upload-audio]"

      measures = page.evaluate_script(<<~JS)
        (() => {
          const apercu = document.querySelector('[data-testid="upload-preview"]')
          const lecteur = document.querySelector('[data-testid="upload-audio"]')
          const taux = Array.from(document.querySelectorAll('[data-testid^="playback-rate-"]'))
          const style = getComputedStyle(apercu)
          return {
            limite: document.documentElement.clientWidth,
            apercuDeborde: apercu.scrollWidth > apercu.clientWidth,
            contenu: Math.round(apercu.clientWidth -
                                parseFloat(style.paddingLeft) - parseFloat(style.paddingRight)),
            gauche: Math.round(lecteur.getBoundingClientRect().left),
            droite: Math.round(lecteur.getBoundingClientRect().right),
            hauts: taux.map((b) => Math.round(b.getBoundingClientRect().top)),
            droites: taux.map((b) => Math.round(b.getBoundingClientRect().right))
          }
        })()
      JS

      assert_not measures["apercuDeborde"], "la zone d'aperçu déborde d'elle-même à 390 px"
      assert_operator measures["gauche"], :>=, 0, "le lecteur sort par la gauche"
      assert_operator measures["droite"], :<=, measures["limite"], "le lecteur sort par la droite"
      # « Pleine largeur » se mesure contre la BOÎTE DE CONTENU de l'aperçu, pas
      # contre 390 : la page a ses marges, et un nombre en dur périmerait au
      # premier changement d'espacement.
      assert_operator measures["droite"] - measures["gauche"], :>=, measures["contenu"] - 2,
                      "le lecteur doit prendre la largeur de l'aperçu " \
                      "(#{measures['droite'] - measures['gauche']} px pour #{measures['contenu']} disponibles)"

      assert_equal 3, measures["hauts"].size
      assert_equal 1, measures["hauts"].uniq.size,
                   "les trois taux doivent rester sur une seule ligne : #{measures['hauts'].inspect}"
      assert measures["droites"].all? { |d| d <= measures["limite"] },
             "un bouton de vitesse sort de l'écran : #{measures['droites'].inspect}"
    end

    screenshot_fullpage "1260-lecteur-audio-page"
  end

  private

    # Capybara remet les COOKIES à zéro entre deux tests, pas le `localStorage` :
    # sans cet oubli explicite, la vitesse choisie par un test déciderait de
    # l'état de départ du suivant, dans un ordre aléatoire (`--seed`).
    #
    # L'oubli se fait AVANT d'ouvrir la page — depuis celle où la connexion nous
    # a laissés, même origine donc même magasin. Le faire sur la page du fichier
    # obligerait à y revenir une seconde fois, et deux `visit` de suite sur la
    # MÊME URL font travailler le cache de Turbo : l'instantané mis en cache
    # s'affiche, on clique dessus, puis le corps frais le remplace et le
    # contrôleur se remonte — le clic est perdu. Mesuré : le clic partait bien
    # (trace de l'événement) et l'écran revenait à ×1.
    def ouvrir_le_lecteur(recording)
      page.execute_script("try { window.localStorage.removeItem('terranova:playback-rate') } catch (e) {}")
      visit upload_path(recording, ancienne: 1)
      assert_selector "[data-testid=upload-playback-rate]", wait: ATTENTE_SERVEUR
    end

    def attendre_le_calme_du_media
      Timeout.timeout(ATTENTE_SERVEUR) do
        sleep 0.05 while page.evaluate_script(
          "document.querySelector('[data-testid=\"upload-audio\"]').seeking")
      end
    end

    def vitesse_du_media
      page.evaluate_script("document.querySelector('[data-testid=\"upload-audio\"]').playbackRate").to_f
    end

    def position_du_media
      page.evaluate_script("document.querySelector('[data-testid=\"upload-audio\"]').currentTime").to_f
    end

    def boutons_enfonces
      all("[data-testid=upload-playback-rate] button[aria-pressed=true]", visible: :all).size
    end

    def attach_upload(filename, content_type, titre: nil)
      recording = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                     recordable: Upload.new, title: titre || filename)
      recording.recordable.file.attach(
        io: File.open(Rails.root.join("test/fixtures/files", filename)),
        filename: filename, content_type: content_type, identify: false)
      recording
    end
end
