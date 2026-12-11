require "application_system_test_case"

# #1177 — LE GESTE RÉEL AU NAVIGATEUR : ranger un fichier ou un dossier DANS un
# dossier du coffre, en glissant.
#
# Le drag & drop HTML5 n'est pas pilotable par le drag natif de Selenium ; on
# synthétise donc les `DragEvent` avec un vrai `DataTransfer` — le contrôleur
# Stimulus, le formulaire, la requête et le serveur sont, eux, les vrais. Même
# patron que `folders_drag_test.rb` (#824).
#
# Le `clientX` est DONNÉ des deux côtés (départ et survol), et c'est le cœur du
# banc : en tri manuel, c'est l'écart horizontal entre les deux qui distingue
# « réordonner » de « ranger dedans ». Un `dragstart` sans position laisserait
# croire à une poussée de plusieurs centaines de pixels, et le banc prouverait
# le contraire de ce qu'il annonce.
class VaultDragMoveTest < ApplicationSystemTestCase
  # Le geste arrêté AU MILIEU : `dragstart` puis `dragover`, sans lâcher. Il vit
  # en constante depuis #1350, pour que les deux `find` qui le nourrissent
  # tiennent sur la même ligne d'appel, sous la reprise partagée.
  GLISSEMENT_SANS_LACHER = <<~JS.freeze
    const [from, to] = [arguments[0], arguments[1]]
    const dt = new DataTransfer()
    const depart = from.getBoundingClientRect()
    from.dispatchEvent(new DragEvent("dragstart", { clientX: depart.left + 8, clientY: depart.top + 4,
                                                    bubbles: true, cancelable: true, dataTransfer: dt }))
    const rect = to.getBoundingClientRect()
    to.dispatchEvent(new DragEvent("dragover", { clientX: depart.left + 8, clientY: rect.top + 4,
                                                 bubbles: true, cancelable: true, dataTransfer: dt }))
  JS

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger de Purnode", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    @dossier = item!(Vault.new, "Archives 2025")
    @doc = item!(Document.new, "Charte du collectif")
    @lien = item!(CloudLink.new(url: "https://exemple.test/plan"), "Plan cadastral")
    sign_in_as @user
  end

  # Glisse la ligne `de` sur la ligne `vers`, avec une poussée horizontale de
  # `pousse` pixels. Retourne la visibilité RÉELLE de la cible au moment du
  # lâcher — c'est ce qui prouve qu'une cible révélée pendant le seul glissement
  # l'était bien.
  def glisser(de, vers, pousse: 0)
    page.execute_script(<<~JS, find(de), vers, pousse)
      const from = arguments[0], pousse = arguments[2]
      const dt = new DataTransfer()
      const depart = from.getBoundingClientRect()
      const x0 = depart.left + 8, y0 = depart.top + 4
      from.dispatchEvent(new DragEvent("dragstart", { clientX: x0, clientY: y0, bubbles: true, cancelable: true, dataTransfer: dt }))

      const to = document.querySelector(arguments[1])
      const visible = !!to && to.getClientRects().length > 0
      if (to) {
        const rect = to.getBoundingClientRect()
        const at = { clientX: x0 + pousse, clientY: rect.top + 4, bubbles: true, cancelable: true, dataTransfer: dt }
        to.dispatchEvent(new DragEvent("dragover", at))
        to.dispatchEvent(new DragEvent("drop", at))
      }
      from.dispatchEvent(new DragEvent("dragend", { bubbles: true, dataTransfer: dt }))
      return visible
    JS
  end

  def ligne(recording) = "[data-testid=vault-item][data-id='#{recording.id}']"

  # (a) Le tri par défaut — aucun réordonnancement n'y existe, donc survoler un
  # dossier suffit : pas de poussée à apprendre.
  test "un fichier glissé sur une ligne de dossier s'y range, dans le tri par défaut" do
    visit vault_path(@vault, ancienne: 1)
    assert_selector ligne(@dossier)

    glisser ligne(@doc), ligne(@dossier)
    assert_eventually(@dossier.id) { @doc.reload.parent_id }

    # ISC-1111 — la liste reflète le déplacement sans que personne ne recharge :
    # l'élément a quitté le niveau courant…
    assert_no_selector ligne(@doc)
    # … et le dossier cible, ouvert, le montre ARRIVÉ (l'aperçu se charge à la
    # première ouverture, donc il ne peut pas servir un contenu périmé).
    # On ouvre le dossier par l'attribut plutôt qu'au clic : le `summary` porte
    # la case de lot ET le lien vers la page du dossier, et le clic de Selenium,
    # qui vise le centre, tombe sur le lien — on quitte la liste au lieu de la
    # déplier. `open` déclenche le même événement `toggle`, donc le même
    # chargement de la frame par `folder-expand`.
    page.execute_script("arguments[0].open = true", find(ligne(@dossier)))
    assert_selector "[data-testid=vault-apercu-item]", text: "Charte du collectif"

    # ISC-1108 — l'atterrissage, sans toast : la ligne du dossier qui a reçu
    # quelque chose pulse une fois.
    assert_selector "#{ligne(@dossier)}.tn-landed"
  end

  test "un dossier se range dans un autre dossier" do
    autre = item!(Vault.new, "Photos")
    visit vault_path(@vault, ancienne: 1)

    glisser ligne(autre), ligne(@dossier)
    assert_eventually(@dossier.id) { autre.reload.parent_id }
  end

  # ISC-1108 — le retour visuel pendant le geste, arrêté AU MILIEU : on part et
  # on survole, sans lâcher.
  test "pendant le glissement, la ligne saisie se soulève et le dossier s'allume" do
    visit vault_path(@vault, ancienne: 1)
    # #1350 — les deux captures sont DANS le bloc de reprise. Le geste s'arrête
    # avant le lâcher : il ne dépose rien, donc un rejeu ne déplace rien deux fois.
    sur_le_noeud_vivant!("glissement arrêté au survol du dossier") do
      page.execute_script(GLISSEMENT_SANS_LACHER, find(ligne(@lien)), find(ligne(@dossier)))
    end

    assert_selector "#{ligne(@lien)}.tn-drag-lifted"
    assert_selector "#{ligne(@dossier)}.tn-drop-host"
    # Un document n'accueille rien : il ne s'allume donc jamais.
    assert_no_selector "#{ligne(@doc)}.tn-drop-host"
    capture_ecran("1177-glissement-en-cours")
  end

  # (b) ISC-1107 — « Remonter dans … » : invisible au repos, révélée pendant le
  # seul glissement, et elle remonte l'élément d'un niveau.
  test "dans un sous-dossier, la cible « Remonter dans … » sort le temps du geste" do
    dedans = Recording.compose!(bucket: @project, creator: @user, parent: @dossier,
                                recordable: Document.new, title: "Devis clôture")
    visit vault_path(@dossier, ancienne: 1)

    # Au repos, le coffre ne gagne aucun rectangle permanent.
    assert_no_selector "[data-testid=vault-move-up-dropzone]", visible: true
    zone = find("[data-testid=vault-move-up-dropzone]", visible: :all)
    assert_equal I18n.t("ui.docs_move_up_to", dossier: @vault.title), zone.text(:all).squish

    assert glisser(ligne(dedans), "[data-testid=vault-move-up-dropzone]"),
           "la cible « Remonter dans … » devrait être révélée pendant le glissement"
    assert_eventually(@vault.id) { dedans.reload.parent_id }
  end

  # La même cible, ARRÊTÉE pendant qu'elle est révélée — c'est la capture qui la
  # montre, puisqu'au repos elle n'existe pas.
  test "la cible « Remonter dans … » se voit, allumée, pendant le geste" do
    dedans = Recording.compose!(bucket: @project, creator: @user, parent: @dossier,
                                recordable: Document.new, title: "Devis clôture")
    visit vault_path(@dossier, ancienne: 1)

    page.execute_script(<<~JS, find(ligne(dedans)))
      const from = arguments[0]
      const dt = new DataTransfer()
      const depart = from.getBoundingClientRect()
      from.dispatchEvent(new DragEvent("dragstart", { clientX: depart.left + 8, clientY: depart.top + 4,
                                                      bubbles: true, cancelable: true, dataTransfer: dt }))
      const to = document.querySelector("[data-testid=vault-move-up-dropzone]")
      const rect = to.getBoundingClientRect()
      to.dispatchEvent(new DragEvent("dragover", { clientX: rect.left + 8, clientY: rect.top + 4,
                                                   bubbles: true, cancelable: true, dataTransfer: dt }))
    JS

    assert_selector "[data-testid=vault-move-up-dropzone].is-drag-over", visible: true
    capture_ecran("1177-remonter-dans")
  end

  test "à la racine du coffre, il n'y a rien au-dessus où remonter" do
    visit vault_path(@vault, ancienne: 1)
    assert_no_selector "[data-testid=vault-move-up-dropzone]", visible: :all
  end

  # (c) ISC-1106 — en tri manuel, le même geste porte deux intentions, et c'est
  # la poussée horizontale qui tranche. Sans poussée : on réordonne, exactement
  # comme avant, et rien n'entre nulle part.
  test "en tri manuel, un glisser sans poussée réordonne et ne range rien dedans" do
    [ @dossier, @doc, @lien ].each_with_index { |r, i| r.update!(position: i) }
    visit vault_path(@vault, sort: "manual", ancienne: 1)
    assert_selector ligne(@lien)

    glisser ligne(@lien), ligne(@dossier), pousse: 0

    assert_eventually([ @lien.id, @dossier.id, @doc.id ]) do
      @vault.children.active.order(:position).pluck(:id)
    end
    assert_equal @vault.id, @lien.reload.parent_id, "sans poussée, rien n'entre dans le dossier"
  end

  test "en tri manuel, une poussée vers la droite range dans le dossier" do
    [ @dossier, @doc, @lien ].each_with_index { |r, i| r.update!(position: i) }
    visit vault_path(@vault, sort: "manual", ancienne: 1)

    glisser ligne(@lien), ligne(@dossier), pousse: 40

    assert_eventually(@dossier.id) { @lien.reload.parent_id }
  end

  # Captures de la PR — l'écran au repos, desktop et mobile.
  test "le coffre au repos, desktop et mobile" do
    visit vault_path(@vault, ancienne: 1)
    assert_selector ligne(@dossier)
    capture_ecran("1177-coffre")
  end

  private
    def item!(recordable, titre)
      Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: recordable, title: titre)
    end

    # Desktop 1440 et mobile 390 — les deux largeurs que la PR doit montrer.
    def capture_ecran(nom)
      dossier = Rails.root.join("tmp", "screenshots")
      FileUtils.mkdir_p(dossier)
      { "desktop" => [ 1440, 900 ], "mobile" => [ 390, 844 ] }.each do |label, taille|
        page.driver.browser.manage.window.resize_to(*taille)
        page.save_screenshot(dossier.join("#{nom}-#{label}.png").to_s)
      end
      page.driver.browser.manage.window.resize_to(1440, 900)
    end
end
