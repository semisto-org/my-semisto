require "application_system_test_case"

# ISC-1229/1230 (#1240) — LE CADRE DES ÉDITEURS DE LA FICHE BUILDER.
#
# La fiche Builder rend le MÊME `shared/rich_editor` qu'un commentaire de
# message — mais sous le layout `interface`, qui ne liait pas la feuille du gem
# Lexxy. Mesuré avant la correction : `lexxy-toolbar` retombait en
# `display: inline`, 21 px de haut et 0 de padding, là où le même éditeur sous
# le layout `application` est en `flex`, 49 px, padding 6 px. La barre se tassait
# en une rangée d'icônes minuscules, son filet ne traversait plus le cadre, et
# le champ cessait de se lire comme un champ.
#
# CE BANC MESURE, il ne regarde pas : `getComputedStyle` des deux côtés, et
# l'éditeur du fil d'un message sert de RÉFÉRENCE — on n'écrit aucune valeur
# attendue en dur, on exige l'ÉGALITÉ. C'est la seule forme d'assertion qui
# survit à un changement de charte : le jour où le cadre change, il change des
# deux côtés ou ce banc parle.
class BuilderEditorFrameTest < ApplicationSystemTestCase
  # Le relevé d'un cadre : ce qui fait qu'un champ EST un champ (bordure, fond,
  # hauteur d'invite) et que sa barre est bien montée (flex, hauteur, padding —
  # la mécanique du gem), plus l'ordre frère garanti par le partial.
  MESURE = <<~JS.freeze
    (selecteur) => {
      const cadre = document.querySelector(selecteur)
      if (!cadre) return null
      const s = getComputedStyle(cadre)
      const barre = cadre.querySelector("lexxy-toolbar")
      const editeur = cadre.querySelector("lexxy-editor")
      const contenu = cadre.querySelector(".lexxy-editor__content")
      const bs = barre ? getComputedStyle(barre) : {}
      return JSON.stringify({
        borderTopWidth: s.borderTopWidth,
        borderTopColor: s.borderTopColor,
        borderRadius: s.borderTopLeftRadius,
        backgroundColor: s.backgroundColor,
        barreDisplay: bs.display || null,
        barreHeight: bs.height || null,
        barrePadding: bs.paddingTop || null,
        barreFiletBas: bs.borderBottomWidth || null,
        contenuMinHeight: contenu ? getComputedStyle(contenu).minHeight : null,
        contenuPadding: contenu ? getComputedStyle(contenu).padding : null,
        barreAvantEditeur: !!(barre && editeur && barre.nextElementSibling === editeur &&
                              barre.parentElement === cadre && editeur.parentElement === cadre)
      })
    }
  JS

  setup do
    @projet = Project.builder
    @batisseur = User.create!(email_address: "cadre-1240@example.com", password: "password",
                              first_name: "Bea", last_name: "Bâtisseuse")
    @hub = hubs(:wallonie)
    Membership.create!(user: @batisseur, hub: @hub, role: "member")
    InterfaceGrant.create!(user: @batisseur, interface: "builder", hub: nil)

    @demande = Recording.compose!(bucket: @projet, creator: @batisseur,
                                  recordable: BuilderRequest.new(kind: "bug"),
                                  title: "Le calendrier saute une semaine")
    @demande.recordable.update!(body: "<div>Vu ce matin sur mobile.</div>")

    # La RÉFÉRENCE : le composeur de commentaire d'un message, dans un projet.
    # Session Academy : la page v1 d'un message d'un projet ordinaire est celle de l'app React (#293).
    @projet_reference = Project.create!(hub: @hub, name: "Session IT", kind: "academy", creator: @batisseur)
    @projet_reference.project_memberships.create!(user: @batisseur)
    tableau = @projet_reference.install_tool!(kind: "message_board", name: "Annonces",
                                              creator: @batisseur).root_recording
    @message = Recording.compose!(bucket: @projet_reference, creator: @batisseur, parent: tableau,
                                  recordable: Message.new, title: "Belle récolte")
  end

  test "les deux éditeurs de la fiche Builder rendent le cadre du composeur de commentaire" do
    sign_in_as @batisseur

    visit message_path(@message)
    branche!("[data-testid=comment-form]")
    reference = mesurer("[data-testid=comment-form] .tn-editor")

    # La barre du gem EST montée sur la référence — sans quoi l'égalité qui suit
    # ne prouverait plus rien (deux cadres également cassés sont égaux).
    assert_equal "flex", reference["barreDisplay"],
                 "la référence elle-même n'a pas la feuille de Lexxy : le banc ne peut rien comparer"

    visit builder_request_path(@demande)
    branche!("[data-testid=builder-notes]")
    branche!("[data-testid=comment-form]")

    {
      "les notes internes" => "[data-testid=builder-notes] .tn-editor",
      "le composeur de commentaire" => "[data-testid=comment-form] .tn-editor"
    }.each do |quoi, selecteur|
      mesure = mesurer(selecteur)

      # ISC-1230 — la garde nue : un cadre, pas une zone de saisie nue.
      refute_equal "0px", mesure["borderTopWidth"], "#{quoi} : le cadre n'a pas de bordure"
      refute_includes [ "rgba(0, 0, 0, 0)", "transparent" ], mesure["backgroundColor"],
                      "#{quoi} : le cadre n'a pas de fond opaque"
      assert mesure["barreAvantEditeur"],
             "#{quoi} : la barre n'est pas le frère qui précède `lexxy-editor` dans le même `.tn-editor`"

      # ISC-1229 — et le MÊME cadre que la référence, mesuré au pixel.
      assert_equal reference, mesure, "#{quoi} : le cadre diffère du composeur de commentaire d'un message"
    end

    # ISC-1229, le PLACEHOLDER — `content: attr(placeholder)` vit dans la feuille
    # du gem (lexxy-editor.css l. 422) : sans elle, le texte d'invite ne s'écrit
    # nulle part, et la zone de saisie est vraiment nue. C'est la moitié du
    # symptôme que l'issue décrit, et elle se lit sur le pseudo-élément.
    # `lexxy-editor--empty` est posée par le JS du gem (lexxy.js l. 17885) APRÈS
    # le montage de la zone : lire le pseudo-élément sans l'attendre rend
    # « none », et c'est ce qu'un banc sous trois workers a mesuré.
    assert_selector "[data-testid=builder-notes] lexxy-editor.lexxy-editor--empty",
                    visible: :all, wait: ATTENTE_SERVEUR
    invite = page.evaluate_script(<<~JS)
      getComputedStyle(document.querySelector("[data-testid=builder-notes] .lexxy-editor__content"), "::before").content
    JS
    assert_includes invite.to_s, I18n.t("builder.notes.placeholder"),
                    "les notes internes : le texte d'invite ne s'affiche pas (feuille de Lexxy absente ?)"
  end

  private

  # Attendre que Lexical ait MONTÉ sa zone : `lexxy-editor` est dans le HTML
  # servi, `.lexxy-editor__content` naît du JS. Mesurer avant, c'est mesurer un
  # `null` — et l'égalité de deux relevés incomplets passe au vert pour rien.
  def branche!(porteur)
    assert_selector "#{porteur} .lexxy-editor__content[contenteditable]",
                    visible: :all, wait: ATTENTE_SERVEUR
  end

  def mesurer(selecteur)
    releve = page.evaluate_script("(#{MESURE})(#{selecteur.to_json})")
    assert releve, "aucun `.tn-editor` derrière #{selecteur}"
    mesure = JSON.parse(releve)
    refute_nil mesure["contenuMinHeight"], "#{selecteur} : la zone de saisie n'est pas montée — relevé vide"
    mesure
  end
end
