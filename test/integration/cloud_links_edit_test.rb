require "test_helper"

# #817 — un lien cloud n'était PAS modifiable : `resources :cloud_links, only:
# [:show]`. Une URL fautive était définitive — il fallait mettre le lien à la
# corbeille et le recréer, en perdant au passage ses commentaires, ses boosts et
# son fil d'activité.
#
# Et la colonne `service` existait, le contrôleur la permettait… mais aucun
# formulaire ne la posait. Elle était vide partout, et rien ne distinguait un
# lien Drive d'un lien Figma dans un coffre qui en compte trente.
class CloudLinksEditTest < ActionDispatch::IntegrationTest
  HAIRLINE = %(<p>Avant</p><action-text-attachment content-type="application/vnd.actiontext.horizontal-divider" content="&lt;hr&gt;"></action-text-attachment>).freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user, access: "all_access")
    @project.project_memberships.find_or_create_by!(user: @user)
    @vault = @project.install_tool!(kind: "vault", creator: @user).root_recording
    @link = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                               recordable: CloudLink.new(url: "https://exemple.test/faute"),
                               title: "Tableur de suivi")
  end

  # ── Éditer ──────────────────────────────────────────────────────────────────
  test "corriger l'URL d'un lien, sans le recréer" do
    assert_no_difference -> { Recording.count } do
      patch cloud_link_path(@link),
            params: { cloud_link: { url: "https://drive.google.com/file/d/correct",
                                    title: "Tableur de suivi 2027",
                                    notes: "<div>Feuille « Plantations ».</div>" } }
    end
    assert_redirected_to cloud_link_path(@link)

    @link.reload
    assert_equal "https://drive.google.com/file/d/correct", @link.recordable.url
    assert_equal "Tableur de suivi 2027", @link.title
    assert_match(/Plantations/, @link.recordable.notes.to_s)
  end

  test "un titre vidé retombe sur l'URL plutôt que de laisser un lien sans nom" do
    patch cloud_link_path(@link), params: { cloud_link: { url: "https://exemple.test/a", title: "  " } }
    assert_equal "https://exemple.test/a", @link.reload.title
  end

  test "une URL vidée est refusée, et le refus se dit" do
    patch cloud_link_path(@link), params: { cloud_link: { url: "" } }
    assert_redirected_to edit_cloud_link_path(@link)
    assert flash[:alert].present?
    assert_equal "https://exemple.test/faute", @link.reload.recordable.url
  end

  test "l'édition laisse une trace dans le fil d'activité" do
    assert_difference -> { Event.where(target: @link, action: "updated").count }, 1 do
      patch cloud_link_path(@link), params: { cloud_link: { url: "https://exemple.test/b" } }
    end
  end

  test "l'écran de modification est celui de l'app React" do
    get edit_cloud_link_path(@link)
    assert_redirected_to "/app/projects/#{@project.id}/documents/link/#{@link.id}"
  end

  test "des notes à pièce non-fichier (filet) se modifient dans l'app React" do
    @link.recordable.update!(notes: "<p>Avant</p>")
    ActionText::RichText.where(record: @link.recordable).update_all(body: HAIRLINE) # corps déjà stocké, hors tri
    get edit_cloud_link_path(@link)
    assert_redirected_to "/app/projects/#{@project.id}/documents/link/#{@link.id}"
  end

  test "des notes avec une image d'adresse relative se modifient encore en v1 : pas de renvoi vers React" do
    @link.recordable.update!(notes: "<p>Avant</p>")
    ActionText::RichText.where(record: @link.recordable).update_all(body: %(<p>Avant</p><img src="pomme.png">))
    get edit_cloud_link_path(@link)
    assert_response :success
    assert_equal "https://exemple.test/faute", css_select("[data-testid=cloud-link-url]").sole["value"]
    assert_equal "Tableur de suivi", css_select("[data-testid=cloud-link-title]").sole["value"]
    assert_select "[data-testid=cloud-link-service]", 1
  end

  # La page du lien est celle de l'app React, qui porte son propre « Modifier ce lien »
  # (`LienCloud.test.tsx`) : la v1 y redirige. La carte du coffre, elle, mène toujours au
  # formulaire d'édition.
  test "la carte du coffre mène à l'édition" do
    # Sur la carte du coffre, on vise le LIEN lui-même : le `data-testid` de
    # l'entrée « Modifier » du ••• arrive par une autre PR (#816), et l'ajouter
    # ici toucherait le même fichier pour rien.
    get vault_path(@vault, ancienne: 1)
    assert_response :success
    assert_select "a[href=?]", edit_cloud_link_path(@link)
  end

  test "un non-membre d'un projet invite_only ne peut pas éditer" do
    @project.update!(access: "invite_only")
    other = users(:two)
    Membership.find_or_create_by!(user: other, hub: @hub) { |m| m.role = "member" }
    sign_in_as other
    post switch_hub_path(@hub)

    # #1170 — le formulaire s'OUVRE (« pas de projet secret ») ; la sauvegarde,
    # elle, est refusée au modèle. Masquer l'écran n'aurait jamais été la
    # frontière : c'est le 403 ci-dessous qui l'est.
    get edit_cloud_link_path(@link)
    assert_redirected_to "/app/projects/#{@project.id}/documents/link/#{@link.id}"

    patch cloud_link_path(@link), params: { cloud_link: { url: "https://detourne.test" } }
    assert_response :forbidden
    assert_equal "https://exemple.test/faute", @link.reload.recordable.url
  end

  # ── Le service ──────────────────────────────────────────────────────────────
  test "le service se déduit de l'URL" do
    {
      "https://drive.google.com/file/d/x" => "google_drive",
      "https://www.dropbox.com/s/x"       => "dropbox",
      "https://www.figma.com/file/x"      => "figma",
      "https://equipe.sharepoint.com/a"   => "onedrive",
      "https://youtu.be/abc"              => "youtube",
      "https://exemple.test/doc"          => nil,
      "pas une url du tout"               => nil
    }.each do |url, expected|
      if expected.nil?
        assert_nil CloudLink.detect_service(url), url
      else
        assert_equal expected, CloudLink.detect_service(url), url
      end
    end
  end

  test "le service choisi à la main l'emporte sur la déduction" do
    patch cloud_link_path(@link), params: { cloud_link: { url: "https://exemple.test/nextcloud", service: "nextcloud" } }
    assert_equal "nextcloud", @link.reload.recordable.effective_service
  end

  # La colonne est LIBRE depuis toujours (l'API la permet sans contrainte) et des
  # valeurs hors registre existent déjà en base. Elles ne doivent rien casser.
  test "une valeur de service hors registre retombe sur la déduction" do
    @link.recordable.update!(url: "https://docs.google.com/x", service: "google_docs")
    assert_equal "google_drive", @link.reload.recordable.effective_service
    assert_equal "Google Drive", @link.recordable.service_label
  end

  # Sur la page du lien (l'app React, la v1 y redirige), le service s'affiche : `LienCloud.test.tsx`.
  test "l'icône du service apparaît sur la carte du coffre" do
    @link.recordable.update!(url: "https://drive.google.com/file/d/x")

    get vault_path(@vault, ancienne: 1)
    assert_response :success
    badge = css_select("[data-testid=cloud-service-badge]").sole
    assert_equal "google_drive", badge["data-service"]
    assert_equal "Google Drive", badge["title"]
  end

  test "un service inconnu ne pose aucune pastille" do
    get vault_path(@vault, ancienne: 1) # URL exemple.test → rien à reconnaître
    assert_response :success
    assert_select "[data-testid=cloud-service-badge]", 0
  end

  test "le formulaire de création porte lui aussi le choix du service" do
    get new_vault_cloud_link_path(@vault, retour: "academio") # le composeur v1 ; sans `return_to`, React le sert
    assert_response :success
    assert_select "[data-testid=cloud-link-service]", 1
    assert_select "[data-testid=cloud-link-url]", 1
  end

  # `flash.cloud_links.created` n'existait PAS : le contrôleur l'appelait depuis
  # toujours et l'écran affichait « Translation missing » après chaque création.
  test "la création annonce enfin quelque chose de lisible" do
    post vault_cloud_links_path(@vault), params: { cloud_link: { url: "https://www.notion.so/x", title: "Notes" } }
    assert_redirected_to vault_path(@vault)
    assert_equal I18n.t("flash.cloud_links.created"), flash[:notice]
    assert_no_match(/translation missing/i, flash[:notice])
  end
end
