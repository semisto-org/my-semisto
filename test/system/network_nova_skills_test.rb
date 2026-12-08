require "application_system_test_case"

# ISC-621 (#778), porté dans l'app React : un·e superadmin ouvre `/network`,
# suit le lien « Savoirs de Nova », écrit un savoir global dans l'éditeur riche,
# le voit listé, et ajoute un dépôt GitHub global au passage.
class NetworkNovaSkillsSystemTest < ApplicationSystemTestCase
  setup { @user = users(:one).tap { |u| u.update!(superadmin: true) } }

  # La frappe headless se perd par moments ; un champ React contrôlé ne lit pas
  # une valeur posée par `value =` : on passe par le setter natif, puis
  # l'événement `input` que React écoute.
  def ecrire_dans_react(selecteur, texte)
    page.execute_script(<<~JS, find(selecteur), texte)
      const [champ, valeur] = arguments
      const setter = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(champ), "value").set
      setter.call(champ, valeur)
      champ.dispatchEvent(new Event("input", { bubbles: true }))
    JS
  end

  test "un superadmin atteint les savoirs du réseau depuis /network, en écrit un et ajoute un dépôt global" do
    sign_in_as @user

    visit network_root_path
    assert_current_path "/app/network/hubs"
    # La table des hubs doit être RENDUE avant le clic : cliquer pendant que le
    # document charge encore, et le navigateur avale la navigation.
    assert_selector "[data-testid=network-hubs] [data-testid=hub-row]", minimum: 1, wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=network-nova-skills-link]", wait: ATTENTE_SERVEUR
    js_click("[data-testid=network-nova-skills-link]")

    assert_selector "[data-testid=network-nova-skills]", wait: ATTENTE_SERVEUR
    assert_current_path "/app/network/nova"
    assert_selector "[data-testid=network-nova-skills-empty]"

    js_click("[data-testid=network-nova-skill-new]")
    assert_selector "[data-testid=network-nova-form]", wait: ATTENTE_SERVEUR
    ecrire_dans_react("[data-testid=network-nova-skill-title]", "Comment fonctionne Terranova")
    ecrire_dans_react("[data-testid=network-nova-skill-usage]", "Quand on te demande où vit une information")
    # `send_keys` se perd sous un Chrome chargé ; `insertText` passe par le
    # chemin d'entrée du navigateur, qui émet l'`input` que l'éditeur écoute.
    page.execute_script(<<~JS, find("#network-nova-body"), "Tout est un Recording.")
      const [zone, texte] = arguments
      zone.focus()
      document.execCommand("insertText", false, texte)
    JS
    assert_selector "#network-nova-body", text: "Tout est un Recording."
    js_click("[data-testid=network-nova-skill-submit]")

    assert_selector "[data-testid=settings-announcement]", text: "Savoir « Comment fonctionne Terranova » ajouté pour tout le réseau.",
                                                            wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=network-nova-skill]", text: "Comment fonctionne Terranova"
    skill = NovaSkill.find_by!(title: "Comment fonctionne Terranova")
    assert_nil skill.hub_id, "le savoir écrit sur l'écran réseau est GLOBAL"
    assert_includes skill.corps, "Tout est un Recording."

    # Le dépôt global.
    ecrire_dans_react("[data-testid=network-nova-repo-url]", "https://github.com/semisto/nova-skills")
    js_click("[data-testid=network-nova-repo-add]")
    assert_selector "[data-testid=network-nova-repo]", text: "semisto/nova-skills", wait: ATTENTE_SERVEUR
    assert_nil NovaSkillRepo.order(:created_at).last.hub_id

    screenshot_fullpage("network-nova-skills") # -> desktop + mobile
  end
end
