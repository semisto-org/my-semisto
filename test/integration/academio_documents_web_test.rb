require "test_helper"

# 2026-10-08 (Michael) — les Docs & Files du projet Academy DANS la lentille.
# Ce que ces tests épinglent : c'est LE MÊME coffre (un lien cloud posé dans le
# projet s'y voit, un lien posé depuis la lentille se voit dans le projet), les
# gestes ramènent dans la lentille, et l'accès reste celui du projet.
#
# v2 (2026-12) : l'adresse du coffre du pôle mène à l'écran React `/app/academy/documents` ; la page v1 reste servie en
# `?ancienne=1` (sondes des lentilles, bancs), et c'est elle que lisent les tests qui suivent. Ses liens, filtres et gestes
# portent le paramètre : sans lui, chaque clic quitterait la v1 pour l'écran React.
class AcademioDocumentsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    @hub.ensure_default_poles!
    @pole = @hub.poles.find_by!(canonical_key: "academy")
    @projet = Project.create!(hub: @hub, name: "Academy", kind: "circle", creator: @user, pole: @pole,
                              featured: true, access: "invite_only")
    @projet.project_memberships.create!(user: @user)
    @coffre = @projet.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
  end

  def lien(titre, parent: @coffre)
    Recording.compose!(bucket: @projet, creator: @user, parent: parent,
                       recordable: CloudLink.new(url: "https://docs.google.com/spreadsheets/d/x", service: "google_drive"),
                       title: titre)
  end

  test "l'onglet Documents rend le coffre du projet Academy" do
    lien("Suivi des inscriptions 2027")

    get academio_documents_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=academio-tab-documents][aria-current=page]"
    assert_select "[data-testid=academio-documents] [data-testid=vault-list]"
    assert_match "Suivi des inscriptions 2027", response.body
    # Les filtres et tris restent dans la lentille, et dans la page v1.
    assert_select "[data-testid=vault-filter][href^='#{academio_documents_path}'][href*='ancienne=1']"
    assert_select "[data-testid=vault-filter][href^='#{vault_path(@coffre)}']", count: 0
  end

  test "le projet maison est le projet à la une du pôle, pas une session ni un autre projet" do
    Project.create!(hub: @hub, name: "Bootcamp", kind: "circle", creator: @user, pole: @pole)
    Project.create!(hub: @hub, name: "Session de taille", kind: "academy", creator: @user, pole: @pole)

    assert_equal @projet, @pole.projet_maison
  end

  test "un lien cloud posé depuis la lentille est dans le coffre du projet, et y ramène" do
    assert_difference -> { @coffre.children.where(recordable_type: "CloudLink").count }, 1 do
      post vault_cloud_links_path(@coffre),
           params: { retour: "academio", cloud_link: { url: "https://docs.google.com/spreadsheets/d/y", title: "Budget 2027", service: "google_drive" } }
    end
    assert_redirected_to academio_documents_path(dossier: @coffre.id)

    # Posé depuis la page v1 (`?ancienne=1`), le geste revient à la page v1.
    post vault_cloud_links_path(@coffre, ancienne: 1),
         params: { retour: "academio", cloud_link: { url: "https://docs.google.com/spreadsheets/d/w", title: "Budget 2028", service: "google_drive" } }
    assert_redirected_to academio_documents_path(dossier: @coffre.id, ancienne: 1)
    follow_redirect!
    assert_response :success
    assert_match "Budget 2027", response.body
    assert_match "Budget 2028", response.body

    # Sans `retour`, le geste ramène au coffre du projet, comme avant.
    post vault_cloud_links_path(@coffre),
         params: { cloud_link: { url: "https://exemple.test/z", title: "Autre", service: "other" } }
    assert_redirected_to vault_path(@coffre)
  end

  test "le formulaire de lien cloud ouvert depuis la lentille y revient" do
    get new_vault_cloud_link_path(@coffre, retour: "academio")
    assert_response :success
    assert_select "input[type=hidden][name=retour][value=academio]"
    assert_select "a[href='#{academio_documents_path(dossier: @coffre.id)}']"
    assert_select "input[type=hidden][name=ancienne]", 0

    # Ouvert depuis la page v1, le formulaire garde la page v1 : lien retour et champ caché portent le paramètre.
    get new_vault_cloud_link_path(@coffre, retour: "academio", ancienne: 1)
    assert_select "input[type=hidden][name=ancienne][value='1']"
    assert_select "a[href='#{academio_documents_path(dossier: @coffre.id, ancienne: 1)}']"
  end

  test "un sous-dossier s'ouvre dans la lentille ; un coffre étranger retombe sur la racine" do
    dossier = Recording.compose!(bucket: @projet, creator: @user, parent: @coffre,
                                 recordable: Vault.new, title: "Conventions")
    lien("Convention Experience v1", parent: dossier)

    get academio_documents_path(ancienne: 1)
    assert_select "a[href='#{academio_documents_path(dossier: dossier.id, ancienne: 1)}']"

    get academio_documents_path(dossier: dossier.id, ancienne: 1)
    assert_response :success
    # 2026-10-28 — la remontée est le fil d'Ariane : Academy › Documents.
    assert_select "[data-testid=perma-crumbs] a[href=?]", academio_documents_path, text: "Documents"
    assert_select "[data-testid=academio-documents-folder]", text: "Conventions"
    assert_match "Convention Experience v1", response.body

    # Deux crans plus bas, le dossier parent s'intercale dans le fil.
    sous_dossier = Recording.compose!(bucket: @projet, creator: @user, parent: dossier,
                                      recordable: Vault.new, title: "Archives")
    get academio_documents_path(dossier: sous_dossier.id, ancienne: 1)
    assert_select "[data-testid=perma-crumbs]", text: /Academy\s*›\s*Documents\s*›\s*Conventions/
    assert_select "[data-testid=perma-crumbs] a[href=?]", academio_documents_path(dossier: dossier.id, ancienne: 1), text: "Conventions"

    autre = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    autre.project_memberships.create!(user: @user)
    coffre_etranger = autre.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    lien("Secret du verger", parent: coffre_etranger)

    get academio_documents_path(dossier: coffre_etranger.id, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=academio-documents-folder]", count: 0
    assert_no_match "Secret du verger", response.body
  end

  test "sans projet du pôle, la page le dit" do
    @projet.update!(pole: nil)

    get academio_documents_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=academio-documents-absent]", text: /Aucun projet du pôle Academy/
  end

  test "sans outil Docs et fichiers, la page le dit" do
    @projet.tools.where(kind: "vault").update_all(enabled: false)

    get academio_documents_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=academio-documents-absent]", text: /n'a pas d'outil Docs et fichiers/
  end

  # Décision du 2026-09-09 (#1170) : tout projet se LIT, seul·e un·e membre y
  # écrit. La lentille ne donne ni plus ni moins que le projet.
  test "la lentille ne passe pas outre l'accès au projet : lecture seule hors membres" do
    autre = User.create!(full_name: "Mohammad", email_address: "mohammad@example.test", password: "secret-123456")
    @hub.memberships.create!(user: autre, role: "member")
    InterfaceGrant.create!(user: autre, interface: "academio", hub: @hub)
    lien("Suivi des inscriptions 2027")
    sign_in_as autre
    post switch_hub_path(@hub)

    get academio_documents_path(ancienne: 1)
    assert_response :success
    assert_match "Suivi des inscriptions 2027", response.body
    assert_select "[data-testid=vault-new-menu]", count: 0
    assert_select "[data-testid=vault-dropzone][data-controller]", count: 0

    sign_in_as @user
    post switch_hub_path(@hub)
    get academio_documents_path(ancienne: 1)
    assert_select "[data-testid=vault-new-menu]"
  end

  test "sans grant academio, l'onglet est refusé, et jamais redirigé vers l'écran React" do
    InterfaceGrant.where(user: @user, interface: "academio").delete_all
    get academio_documents_path
    assert_response :redirect
    assert_not_includes response.location, "/app/academy", "le refus de la lentille reste un refus"
  end

  # ── v2 : l'adresse mène à l'écran React ────────────────────────────────

  test "la racine du coffre mène à l'écran React ; le tri, le type et l'extension voyagent, bornés" do
    get academio_documents_path
    assert_redirected_to "/app/academy/documents"
    get academio_documents_path(sort: "manual", type: "uploads", file_type: "PDF")
    assert_redirected_to "/app/academy/documents?#{{ fichier: "pdf", tri: "manuel", type: "fichiers" }.to_query}"
    get academio_documents_path(sort: "name", type: "folders")
    assert_redirected_to "/app/academy/documents?#{{ tri: "nom", type: "dossiers" }.to_query}"
    # Le tri par défaut, un tri ou un type inconnu, une extension qui n'en est pas, un tableau forgé : rien ne voyage.
    [ { sort: "kind" }, { sort: "n-importe-quoi" }, { type: "autre" }, { file_type: "../etc" }, { file_type: [ "pdf" ] }, { q: "plan" } ].each do |params|
      get academio_documents_path(**params)
      assert_redirected_to "/app/academy/documents", params.inspect
    end
  end

  test "un sous-dossier mène à son écran React ; un coffre étranger retombe sur la racine, comme la page v1" do
    dossier = Recording.compose!(bucket: @projet, creator: @user, parent: @coffre, recordable: Vault.new, title: "Conventions")
    get academio_documents_path(dossier: dossier.id)
    assert_redirected_to "/app/academy/documents/#{dossier.id}"
    get academio_documents_path(dossier: @coffre.id)
    assert_redirected_to "/app/academy/documents"

    autre = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    autre.project_memberships.create!(user: @user)
    coffre_etranger = autre.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    get academio_documents_path(dossier: coffre_etranger.id)
    assert_redirected_to "/app/academy/documents"
    assert_no_match coffre_etranger.id.to_s, response.location
  end

  test "un dossier d'un autre hub retombe sur la racine : jamais son id dans la redirection" do
    ailleurs_hub = hubs(:catalunya)
    ailleurs = Project.create!(hub: ailleurs_hub, name: "Ailleurs", kind: "circle", creator: @user)
    coffre = ailleurs.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    get academio_documents_path(dossier: coffre.id)
    assert_redirected_to "/app/academy/documents"
    assert_no_match coffre.id.to_s, response.location
  end

  test "sans projet ou sans coffre, la page absente passe aussi à l'écran React, qui dit lequel" do
    @projet.tools.where(kind: "vault").update_all(enabled: false)
    get academio_documents_path
    assert_redirected_to "/app/academy/documents"
    @projet.update!(pole: nil)
    get academio_documents_path
    assert_redirected_to "/app/academy/documents"
  end

  test "un dossier à la corbeille garde la page v1 (l'écran React ne le lit pas)" do
    dossier = Recording.compose!(bucket: @projet, creator: @user, parent: @coffre, recordable: Vault.new, title: "Vieux plans")
    dossier.update!(status: "trashed")
    get academio_documents_path(dossier: dossier.id)
    assert_response :success
  end

  test "la redirection n'écrit rien : le dossier des formateur·rices naît par le geste de l'écran React" do
    assert_no_difference -> { Recording.count } do
      get academio_documents_path
    end
    assert_redirected_to "/app/academy/documents"
  end

  test "`?ancienne=1` et un cadre Turbo gardent la page v1" do
    get academio_documents_path(ancienne: 1)
    assert_response :success
    get academio_documents_path, headers: { "Turbo-Frame" => "coffre-resultats" }
    assert_response :success
  end

  test "en prise d'identité, la page v1 reste servie" do
    @user.update!(superadmin: true)
    cible = users(:two)
    @hub.memberships.find_or_create_by!(user: cible) { |m| m.role = "member" }
    InterfaceGrant.find_or_create_by!(user: cible, interface: "academio", hub: @hub)
    post network_impersonations_path, params: { user_id: cible.id, hub_id: @hub.id }
    get academio_documents_path
    assert_not response.redirect? && response.location.to_s.include?("/app/"), response.location.to_s
  end
end
