require "application_system_test_case"

# ISC-1139 (#1181) — LE PARCOURS COMPLET DU TERRANOVA BUILDER, AU NAVIGATEUR.
#
# Ce qui ne se prouve QU'ICI : que l'éditeur riche se monte vraiment dans le
# formulaire (il naît d'un custom element, donc d'un module importmap), que le
# geste de dépôt aboutit à une fiche lisible, que le favori posé depuis la barre
# permanente ressort dans la My Bar, et qu'à 390 px rien ne déborde. Un test
# d'intégration voit le HTML ; il ne voit pas une page qui, une fois affichée,
# demande de défiler de côté pour lire un titre.
class BuilderSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:two)
    @user.update!(first_name: "Maëlle", last_name: "Brasseur")
    Project.builder # le bucket, composé une fois pour tout le banc
  end

  test "le parcours complet : déposer, retrouver, commenter, mettre en favori, chercher" do
    sign_in_as @user
    visit builder_root_path
    assert_selector "[data-testid=builder-index]", wait: ATTENTE_SERVEUR

    # ── DÉPOSER ────────────────────────────────────────────────────────────────
    js_click "[data-testid=builder-new]"
    assert_selector "[data-testid=builder-form]", wait: ATTENTE_SERVEUR

    js_fill "builder_request[title]", "Le calendrier saute une semaine"
    js_click "[data-testid=builder-kind-bug]"
    # Le testid plutôt que le nom du custom element : le shell porte d'autres
    # éditeurs (composeur de ping), et viser « lexxy-editor » nu, c'est viser
    # celui que la page a rendu en premier.
    #
    # #1198 — le contournement local de la PR #1201 (`editeur_branche!` +
    # `coller_dans_lediteur!`) est PARTI : sa cause est réparée dans le banc
    # partagé, et un contournement qui survit à sa cause devient une divergence.
    saisir_dans_lediteur!("[data-testid=builder-body-editor]", "Vu ce matin sur mobile.")
    js_submit "[data-testid=builder-submit]"

    assert_selector "[data-testid=builder-request]", wait: ATTENTE_SERVEUR
    assert_text "Merci, ta demande est notée."
    assert_text "Le calendrier saute une semaine"
    assert_selector "[data-testid=builder-status]", text: "Nouveau"
    assert_selector "[data-testid=builder-kind]", text: "Bug"

    # ── COMMENTER (le fil partagé de la spine, rien d'écrit pour le Builder) ──
    saisir_dans_lediteur!("[data-testid=comment-form] lexxy-editor", "Ça me le fait aussi.")
    js_click "[data-testid=comment-form] input[type=submit]"
    assert_text "Ça me le fait aussi.", wait: ATTENTE_SERVEUR

    # ── METTRE EN FAVORI, puis le retrouver dans la My Bar ────────────────────
    js_click "[data-testid=pt-bookmark]"
    assert_selector "[data-testid=pt-bookmark][data-state=on]", wait: ATTENTE_SERVEUR

    visit my_bookmarks_path(ancienne: 1)
    assert_text "Le calendrier saute une semaine", wait: ATTENTE_SERVEUR

    # ── LA RETROUVER DANS « MES DEMANDES » ────────────────────────────────────
    visit builder_requests_path(mine: 1)
    assert_selector "[data-testid=builder-row]", wait: ATTENTE_SERVEUR
    assert_text "Le calendrier saute une semaine"

    # ── ET PAR LA RECHERCHE GLOBALE ───────────────────────────────────────────
    visit search_path(ancienne: 1, q: "calendrier saute")
    assert_text "Le calendrier saute une semaine", wait: ATTENTE_SERVEUR
  end

  test "à 390 px, la liste et la fiche tiennent dans l'écran" do
    demande = composer!("Un tri par pertinence")
    sign_in_as @user

    en_mobile do |largeur|
      [ builder_requests_path, builder_request_path(demande), new_builder_request_path ].each do |chemin|
        visit chemin
        assert_selector "[data-panel]", wait: ATTENTE_SERVEUR
        debordement = sans_debordement!
        assert_operator debordement, :<=, 1, "#{chemin} déborde de #{debordement} px à #{largeur} px"
      end
    end
  end

  # Les captures jointes à la PR — desktop 1440×900, puis mobile 390×844.
  test "capture la liste, la fiche et le formulaire, desktop et mobile" do
    demande = composer!("Le calendrier saute une semaine")
    demande.comment!(creator: users(:one), body: "<div>Ça me le fait aussi.</div>")
    sign_in_as @user

    { "builder-liste" => builder_requests_path,
      "builder-fiche" => builder_request_path(demande),
      "builder-formulaire" => new_builder_request_path }.each do |nom, chemin|
      capturer(nom, chemin)
    end
  end

  private

  # ── #1198 — LE CONTOURNEMENT LOCAL EST PARTI ───────────────────────────────
  #
  # Ce banc portait deux helpers à lui, posés par la PR #1201 faute de périmètre
  # pour réparer la cause : `editeur_branche!` (l'attente sur
  # `data-lexical-editor`) et `coller_dans_lediteur!` (un collage fabriqué, pour
  # contourner la frappe perdue). L'agent de #1201 écrivait explicitement que la
  # cause vivait « dans le helper partagé, pas ici » — elle y est désormais
  # réparée. L'attente est devenue `editeur_pret!` et le geste
  # `saisir_dans_lediteur!`, tous deux dans `application_system_test_case.rb`.

  # ── #1240 — LA MESURE ATTEND QUE LA PAGE SOIT FINIE ────────────────────────
  #
  # Depuis que le layout des lentilles lie la feuille de Lexxy, la barre de
  # l'éditeur est une rangée `flex` en `nowrap` : à 390 px elle mesure ~665 px
  # jusqu'à ce que la mécanique de débordement du gem (le ···) range les
  # derniers boutons, et le document déborde pendant ces quelques images. La
  # mesure d'un coup, juste après `[data-panel]`, lisait cet état transitoire —
  # sous trois workers elle est tombée dessus (« déborde de 315 px »), seule
  # elle passait. Ce qu'on veut savoir, c'est si la page TIENT, pas où elle en
  # était au premier repaint : on relit jusqu'au seuil partagé, et un vrai
  # débordement rougit toujours — simplement 20 s plus tard.
  def sans_debordement!
    mesure = -> {
      page.evaluate_script(
        "Math.ceil(document.documentElement.scrollWidth) - Math.ceil(document.documentElement.clientWidth)"
      )
    }
    debordement = mesure.call
    limite = Process.clock_gettime(Process::CLOCK_MONOTONIC) + ATTENTE_SERVEUR
    while debordement > 1 && Process.clock_gettime(Process::CLOCK_MONOTONIC) < limite
      sleep 0.1
      debordement = mesure.call
    end
    debordement
  end

  def composer!(titre, kind: "bug")
    recording = Recording.compose!(bucket: Project.builder, creator: @user,
                                   recordable: BuilderRequest.new(kind: kind), title: titre)
    recording.recordable.update!(body: "<div>Vu ce matin depuis le téléphone.</div>")
    recording
  end

  def capturer(nom, chemin)
    dossier = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dossier)

    page.driver.browser.manage.window.resize_to(1440, 900)
    visit chemin
    assert_selector "[data-panel]", wait: ATTENTE_SERVEUR
    page.save_screenshot(dossier.join("#{nom}-desktop.png").to_s)

    page.driver.browser.manage.window.resize_to(390, 844)
    visit chemin
    assert_selector "[data-panel]", wait: ATTENTE_SERVEUR
    page.save_screenshot(dossier.join("#{nom}-mobile.png").to_s)

    page.driver.browser.manage.window.resize_to(*DESKTOP)
  end
end
