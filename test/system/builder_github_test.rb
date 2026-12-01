require "application_system_test_case"

# ISC-1174/1176/1177 (#1186) — LA BOUCLE, AU NAVIGATEUR.
#
# Ce que seul ce banc peut dire : que le bloc « Fabrication » se LIT sur la
# fiche, que son bouton mène quelque part, et surtout que le mot de livraison
# arrive dans les Nouveautés AVEC SES IMAGES — un `<action-text-attachment>`
# composé en Ruby peut être parfaitement formé et ne rien afficher.
#
# Nova ET GitHub sont bouchonnés : aucun paquet ne part d'ici.
class BuilderGithubSystemTest < ApplicationSystemTestCase
  include BuilderGithubTestHelper

  # Un VRAI PNG (1 x 1), pas huit octets de signature : les Nouveautés rendent
  # ces pièces jointes par une variante ActiveStorage, et vips refuse net un
  # fichier tronqué (« pngload: end of stream »). La fixture du dépôt fait foi.
  PNG = File.binread(Rails.root.join("test/fixtures/files/avatar.png")).freeze

  CORPS_DE_PR = <<~MD.freeze
    ## Ce que fait la PR
    Rétablit l'affichage de la semaine 34.

    ## 📸 Aperçu
    📸 [Desktop](https://github.com/semisto-org/terranova-2026/blob/agent-screenshots/screenshots/desktop.png)
    📸 [Mobile](https://github.com/semisto-org/terranova-2026/blob/agent-screenshots/screenshots/mobile.png)
  MD

  MOT = "C'est bon : la semaine 34 s'affiche à nouveau dans ton calendrier.\n" \
        "C'est réglé pour toi ? Dis-le-moi avec les boutons sous ce message.\n— Nova".freeze

  ISSUE = <<~MD.freeze
    ## Contexte / problème
    « Je ne vois pas la semaine 34 ».

    ## Critères d'acceptation
    - [ ] La semaine 34 s'affiche.

    ## Périmètre (in / out)
    **In :** l'affichage.

    ## Zones de code concernées
    `app/views/calendario/weeks/_week.html.erb`

    ## Stratégie de test
    Un banc système.

    ## Definition of Done
    Suite verte.
  MD

  setup do
    @auteur = users(:one)
    @batisseur = users(:two)
    @batisseur.update!(first_name: "Bea")
    InterfaceGrant.find_or_create_by!(user: @batisseur, interface: "builder", hub_id: nil)
    Hub.product!
    NovaBuilderVoice.ensure_skill!
    @recording = demande_simple(status: "planned", creator: @auteur)
    @demande = @recording.recordable
  end

  test "de Planifié à Livré : l'issue apparaît sur la fiche, le mot et ses images dans les Nouveautés" do
    sign_in_as @batisseur
    visit builder_request_path(@recording)
    assert_selector "[data-testid=builder-github]", wait: ATTENTE_SERVEUR

    # (a) RIEN N'EST ENCORE PARTI, et le bouton est là — la fiche dit l'état
    #     avant de proposer le geste.
    assert_text I18n.t("builder.github.not_started")
    screenshot_responsive("builder-github-fabrication")

    # (b) LE BOUTON enfile la rédaction ; le job est joué ici, avec Nova et
    #     GitHub bouchonnés — c'est le chemin de production, sans le réseau.
    #     Le bouton PORTE sa confirmation, et c'est ce que ce banc prouve de
    #     lui. Ce qu'il NE prouve PAS, et pourquoi : le passage par la boîte
    #     `window.confirm` elle-même. Un geste scripté ne l'ouvre pas de façon
    #     fiable en headless — `accept_confirm` ne la trouve ni sur un clic ni
    #     sur un `form.requestSubmit` (mesuré ici, trois exécutions) —, et c'est
    #     la limite que documentent déjà `admin_deletes_chat_line_test` et
    #     `mode_reunion_test`. Le GESTE, lui, est éprouvé à la porte du serveur :
    #     `test/integration/builder_github_test.rb` affirme que le bouton enfile
    #     bien la rédaction, et qu'il est fermé sans le grant.
    bouton = find("[data-testid=builder-github-draft]")
    assert_equal I18n.t("builder.github.draft_confirm"), bouton["data-turbo-confirm"]

    faux = faux_github(issue_number: 4242)
    with_github(faux) do
      with_nova([ "TITRE: Afficher la semaine 34\n\n#{ISSUE}" ]) do
        BuilderIssueDraftJob.perform_now(@demande.id)
      end
    end

    visit builder_request_path(@recording)
    assert_selector "[data-testid=builder-github-issue]", text: /4242/, wait: ATTENTE_SERVEUR

    # (c) LA LIVRAISON, jouée elle aussi : deux captures rapatriées depuis la
    #     branche `agent-screenshots`, et un mot en langage utilisateur.
    livrer!
    visit builder_news_path
    assert_text "la semaine 34 s'affiche à nouveau", wait: ATTENTE_SERVEUR

    # LE POINT QUE SEUL LE NAVIGATEUR PROUVE : les deux pièces jointes sont
    # RENDUES comme des images, et non comme un attribut `sgid` inerte.
    assert_selector "[data-testid=builder-news] figure img", count: 2
    screenshot_responsive("builder-github-nouveautes")
  end

  private

  def livrer!
    faux = faux_github(pulls: [ faux_pr(number: 99, body: CORPS_DE_PR) ],
                       contents: { "screenshots/desktop.png" => PNG, "screenshots/mobile.png" => PNG })
    avec_revision("deadbeef") do
      with_github(faux) { with_nova([ MOT ]) { BuilderDeliveryJob.perform_now(@demande.id, 99) } }
    end
  end
end
