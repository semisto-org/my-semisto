require "application_system_test_case"

# ISC-1143/1146 (#1182) — LA CAPTURE, AU NAVIGATEUR.
#
# Deux choses ne se prouvent QU'ICI :
#
#   · le DÉLAI de 300 ms — un test d'intégration voit l'endpoint répondre ; il
#     ne voit pas s'il a été appelé à chaque touche ;
#   · le SEUIL de quatre caractères, pour la même raison ;
#
# ── LA MESURE DU DÉLAI EST INSTRUMENTÉE DANS LA PAGE ─────────────────────────
#
# On ne chronomètre pas depuis Ruby : chaque aller-retour WebDriver coûte des
# millisecondes qu'on compterait à tort dans le délai. On enveloppe `fetch` DANS
# la page, on horodate au moment où l'on pose la valeur, et on lit l'écart au
# retour — deux horloges du même navigateur, aucun réseau entre les deux.
class BuilderCaptureSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:two)
    @user.update!(first_name: "Maëlle", last_name: "Brasseur")
    @projet = Project.builder
    composer!("Le calendrier saute une semaine")
  end

  # ── ISC-1143 — « ÇA RESSEMBLE À… » ──────────────────────────────────────────

  test "en écrivant un titre proche, les demandes voisines apparaissent — après 300 ms, et pas avant 4 caractères" do
    sign_in_as @user
    visit new_builder_request_path
    assert_selector "[data-testid=builder-form]", wait: ATTENTE_SERVEUR

    espionner_fetch!

    # (a) SOUS QUATRE CARACTÈRES : aucune requête. Le seuil est tenu des deux
    #     côtés — le serveur n'indexe pas les mots courts, le client ne va donc
    #     pas chercher une réponse qu'il connaît déjà.
    taper!("cal")
    sleep_court
    assert_equal 0, appels_similaires.size, "« cal » ne doit déclencher aucune requête"
    assert_no_selector "[data-testid=builder-similar-row]"

    # (b) À PARTIR DE QUATRE : la requête part, et la liste se peuple.
    depart = taper!("calendrier")
    assert_selector "[data-testid=builder-similar-row]", text: "Le calendrier saute une semaine",
                    wait: ATTENTE_SERVEUR
    # L'intitulé est rendu en CAPITALES par la feuille de style (`uppercase`) :
    # Selenium rend le texte tel qu'il s'AFFICHE, pas tel qu'il est écrit dans
    # le gabarit. On compare donc sans tenir compte de la casse — ce qu'on veut
    # prouver ici, c'est que le bloc est là, pas la façon dont il est dessiné.
    assert_selector "[data-testid=builder-similar]", text: /ça ressemble à/i
    # ISC-1147 (#1183) — la phrase a suivi le geste : depuis B3, chaque ligne
    # porte son « Moi aussi », et la phrase dit ce que ce bouton fait.
    assert_text "Si c'est la même chose, dis « Moi aussi » : ta voix rejoint la sienne."

    appels = appels_similaires
    assert_equal 1, appels.size, "une frappe posée d'un coup ne doit produire qu'UNE requête"
    ecart = appels.first - depart
    # Le seuil est mesuré à 280 ms et non à 300 : `setTimeout` n'est pas une
    # horloge de précision, et une frame de retard côté navigateur suffirait à
    # faire rougir une borne posée pile sur la valeur. Ce qu'on veut prouver,
    # c'est qu'il y a bien une TEMPORISATION — pas une requête par touche.
    assert_operator ecart, :>=, 280, "la requête est partie après #{ecart.round} ms — la temporisation a sauté"

    # (c) QUAND ÇA NE RESSEMBLE PLUS À RIEN, la liste se vide.
    taper!("zzzz")
    assert_no_selector "[data-testid=builder-similar-row]", wait: ATTENTE_SERVEUR
  end

  # Décision Michael (2026-10-17) — le bouton Feedback de l'en-tête n'ouvre plus
  # cette modale : il mène à un message direct dans la Messagerie. Les tests de
  # la modale (contexte de page, téléphone, captures) sont partis avec elle ;
  # le formulaire reste celui de la lentille Builder, prouvé ci-dessus.

  private

  def composer!(titre, kind: "bug")
    recording = Recording.compose!(bucket: @projet, creator: @user,
                                   recordable: BuilderRequest.new(kind: kind), title: titre)
    recording.recordable.update!(body: "<div>Vu ce matin depuis le téléphone.</div>")
    recording
  end

  # ── L'ESPION SUR `fetch` ────────────────────────────────────────────────────
  #
  # Posé DANS la page : il enregistre l'horodatage de chaque appel à l'endpoint
  # des suggestions. C'est la seule façon honnête de prouver une temporisation —
  # de l'extérieur, on ne voit que le résultat, jamais le nombre d'appels.
  def espionner_fetch!
    page.execute_script(<<~JS)
      window.__similaires = []
      const vrai = window.fetch
      window.fetch = function (...args) {
        const url = String(args[0])
        if (url.includes("/builder/requests/similar")) window.__similaires.push(performance.now())
        return vrai.apply(this, args)
      }
    JS
  end

  def appels_similaires = page.evaluate_script("window.__similaires") || []

  # Pose la valeur d'un coup et déclenche `input` — comme `js_fill`, mais en
  # rendant l'horodatage du navigateur, pour que l'écart mesuré ne contienne
  # aucun aller-retour WebDriver.
  def taper!(texte)
    page.evaluate_script(<<~JS, texte)
      ((valeur) => {
        const champ = document.querySelector("[data-testid=builder-title]")
        champ.value = valeur
        champ.dispatchEvent(new Event("input", { bubbles: true }))
        return performance.now()
      })(arguments[0])
    JS
  end

  # Une attente COURTE et assumée : on prouve ici qu'il ne se passe RIEN, et
  # l'absence n'a pas de condition à attendre. 700 ms laissent largement passer
  # les 300 ms de temporisation — si une requête devait partir, elle serait
  # partie.
  def sleep_court = sleep(0.7)

  # ── DÉPOSER UNE IMAGE SANS DIALOGUE NATIF ───────────────────────────────────
  #
  # Le bouton image de Lexxy ouvre un sélecteur de fichiers du système, qu'un
  # Chrome headless n'affiche pas. On passe donc le `File` à l'éditeur par le
  # MÊME chemin que son `change` (`contents.uploadFiles`) : le téléversement
  # direct ActiveStorage part pour de vrai, et l'attachement ActionText est
  # réel — c'est lui qu'on compte à la fin.
  PNG_1PX = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==".freeze

  def deposer_une_image!
    depose = page.evaluate_script(<<~JS, PNG_1PX)
      ((b64) => {
        const editeur = document.querySelector("[data-testid=builder-body-editor]")
        if (!editeur || !editeur.contents) return false
        const octets = Uint8Array.from(atob(b64), (c) => c.charCodeAt(0))
        const fichier = new File([octets], "capture.png", { type: "image/png" })
        editeur.contents.uploadFiles([fichier], { selectLast: true })
        return true
      })(arguments[0])
    JS
    assert depose, "l'éditeur n'expose pas son chemin de téléversement — le banc ne prouverait rien"
  end

  # L'éditeur BRANCHÉ, pas seulement présent : `data-lexical-editor="true"` est
  # posé par Lexical sur la racine qu'il gouverne, et c'est le seul signal qui
  # dise « écris maintenant » (même garde que `builder_test.rb`).
  def editeur_branche!(selecteur)
    assert_selector "#{selecteur} [contenteditable][data-lexical-editor=true]",
                    visible: :all, wait: ATTENTE_SERVEUR
  end

  # Écrire par COLLAGE : la frappe clavier synthétique se perd dans un éditeur
  # Lexxy sous charge (#1073), le `paste` emprunte le chemin d'entrée de Lexical.
  COLLER_JS = <<~JS.freeze
    (selecteur, texte) => {
      const zone = document.querySelector(selecteur)
      if (!zone) return false
      zone.focus()
      const dt = new DataTransfer()
      dt.setData("text/plain", texte)
      zone.dispatchEvent(new ClipboardEvent("paste", { clipboardData: dt, bubbles: true, cancelable: true }))
      return true
    }
  JS

  def coller_dans_lediteur!(selecteur, texte, extrait: texte)
    rejouer_le_geste!("le collage dans #{selecteur}",
                      arrive: -> { has_selector?(selecteur, text: extrait, wait: 2) }) do
      page.evaluate_script("(#{COLLER_JS})(#{selecteur.to_json}, #{texte.to_json})")
    end
  end
end
