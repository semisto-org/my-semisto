require "application_system_test_case"

# ISC-621 (#778) — le parcours réel : un·e superadmin ouvre `/network`, suit le
# lien « Savoirs de Nova », écrit un savoir dans Lexxy, et le voit listé. Ajoute
# un dépôt GitHub global au passage — c'est le geste qui n'existait nulle part
# dans l'application avant cette issue.
class NetworkNovaSkillsSystemTest < ApplicationSystemTestCase
  setup { @user = users(:one).tap { |u| u.update!(superadmin: true) } }

  # Remplit l'éditeur partagé (Lexxy) par son API — `send_keys` ne synchronise
  # pas toujours avant un submit. On attend la PROMOTION du custom element avant
  # de poser `.value` (patron `docs_files_parity_test`).
  def fill_rich_editor(text)
    assert_selector "lexxy-editor .lexxy-editor__content", wait: 10
    # #1350 — la capture vit sous la reprise partagée : la promotion du custom
    # element REMPLACE le nœud, et c'est exactement la fenêtre visée ici.
    sur_le_noeud_vivant!("éditeur riche des savoirs de Nova") do
      page.execute_script("arguments[0].value = arguments[1]", find("lexxy-editor"), "<div>#{text}</div>")
    end
    assert_selector "lexxy-editor .lexxy-editor__content", text: text, wait: ATTENTE_SERVEUR
  end

  test "un superadmin atteint les savoirs du réseau depuis /network, en écrit un et ajoute un dépôt global" do
    sign_in_as @user

    visit network_root_path
    assert_current_path "/app/network/hubs"
    # La table des hubs doit être RENDUE avant le clic : cliquer une ancre
    # pendant que le document charge encore, et le navigateur avale la
    # navigation (vu une fois au premier démarrage à froid du banc).
    assert_selector "[data-testid=network-hubs] [data-testid=hub-row]", minimum: 1
    find("[data-testid=network-nova-skills-link]").click

    assert_selector "[data-testid=network-nova-skills]"
    assert_current_path network_nova_skills_path
    assert_selector "[data-testid=network-nova-skills-empty]"

    find("[data-testid=network-nova-skill-new]").click
    fill_in "nova_skill[title]", with: "Comment fonctionne Terranova"
    fill_in "nova_skill[usage]", with: "Quand on te demande où vit une information"
    fill_rich_editor("Tout est un Recording.")
    find("[data-testid=network-nova-skill-submit]").click

    assert_current_path network_nova_skills_path
    assert_selector "[data-testid=network-nova-skill]", text: "Comment fonctionne Terranova"
    skill = NovaSkill.find_by!(title: "Comment fonctionne Terranova")
    assert_nil skill.hub_id, "le savoir écrit sur l'écran réseau est GLOBAL"

    # Le dépôt global — le trou que l'issue bouche.
    fill_in "nova_skill_repo[repo_url]", with: "https://github.com/semisto/nova-skills"
    find("[data-testid=network-nova-repo-add]").click
    assert_selector "[data-testid=network-nova-repo]", text: "semisto/nova-skills"
    assert_nil NovaSkillRepo.order(:created_at).last.hub_id

    screenshot_fullpage("network-nova-skills") # -> desktop + mobile
  end
end
