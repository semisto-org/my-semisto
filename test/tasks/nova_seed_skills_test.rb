require "test_helper"
require "rake"

# ISC-623 (#779) — le savoir fondateur « Comment fonctionne Terranova », semé en
# savoir GLOBAL par `nova:seed_skills`.
#
# Ce que ce banc protège vraiment n'est pas la tâche rake — c'est le TEXTE. Un
# savoir collé à chaque prompt de Nova ne vaut que s'il est exact : le jour où
# un outil est renommé ou retiré, le skill continuerait de promettre un geste
# disparu, et Nova raconterait l'avoir fait. Le test des capacités ci-dessous
# est le seul endroit où ce mensonge peut être arrêté.
class NovaSeedSkillsTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("nova:seed_skills")
    Rails.cache.clear
  end

  teardown { Rails.cache.clear }

  def sow_seeds
    task = Rake::Task["nova:seed_skills"]
    task.reenable
    capture_io { task.invoke }
  end

  def founder_user
    NovaSkill.find_by!(title: NovaSeedSkills::FONDATEUR, hub_id: nil)
  end

  # ── Le semis ───────────────────────────────────────────────────────────────

  test "la tâche crée le savoir fondateur, global et actif" do
    sow_seeds

    skill = founder_user
    assert_nil skill.hub_id, "un savoir qui décrit le PRODUIT vaut pour tous les hubs"
    assert skill.enabled?
    assert_equal NovaSkill::KNOWLEDGE, skill.kind
    assert skill.usage.present?, "la ligne « quand l'utiliser » prépare le futur sommaire"
    assert skill.plain_body.present?
  end

  test "rejouer la tâche ne crée pas de doublon" do
    sow_seeds
    sow_seeds
    sow_seeds

    assert_equal 1, NovaSkill.where(title: NovaSeedSkills::FONDATEUR, hub_id: nil).count
  end

  # L'idempotence utile n'est pas « ne rien casser » : c'est RESTAURER. La tâche
  # est le chemin de pose en production ; si le texte de référence bouge, la
  # rejouer doit propager le nouveau, pas laisser l'ancien en place.
  test "rejouer la tâche restaure un corps modifié en base" do
    sow_seeds
    skill = founder_user
    skill.body = "Un texte de remplacement qui n'a rien à voir."
    skill.save!

    sow_seeds

    assert_equal 1, NovaSkill.where(title: NovaSeedSkills::FONDATEUR, hub_id: nil).count
    assert_not_includes skill.reload.plain_body, "rien à voir"
    assert_includes skill.plain_body, "1. La carte."
  end

  test "la tâche dit ce qu'elle a fait, et le second passage dit inchangé" do
    first, = sow_seeds
    assert_match(/créé/, first)

    second, = sow_seeds
    assert_match(/inchangé/, second)
  end

  # ── Le texte ───────────────────────────────────────────────────────────────

  # 4 000 caractères : ce savoir part dans CHAQUE prompt de Nova. Un savoir long
  # est un savoir qu'on paie à chaque bonjour.
  test "le corps tient sous 4 000 caractères de texte brut" do
    sow_seeds

    length = founder_user.plain_body.length
    assert_operator length, :<, 4_000, "le corps fait #{length} caractères"
  end

  test "le corps couvre les six points du mode d'emploi" do
    sow_seeds
    body = founder_user.plain_body

    [
      "1. La carte.",
      "2. Chercher, dans cet ordre.",
      "3. Ce que tu vois, et ce que tu ne vois pas.",
      "4. L'économie de la boucle.",
      "5. Livrer.",
      "6. Tes limites, dites franchement."
    ].each { |point| assert_includes body, point }
  end

  # Les quatre faits que Nova ignorait, et qui lui coûtaient des tours : la
  # recherche par titre seulement, le périmètre « projets dont elle est membre »,
  # le plafond de la boucle, et la porte de sortie quand un savoir lui manque.
  test "le corps porte les faits qui font gagner des tours" do
    sow_seeds
    body = founder_user.plain_body

    assert_includes body, "titres"
    assert_includes body, "projets dont tu es membre"
    assert_includes body, "douze tours"
    assert_includes body, "Proposition de savoir"
  end

  test "le plafond annoncé est bien celui de la boucle" do
    sow_seeds

    assert_equal 12, NovaBrain::MAX_TURNS,
      "le corps annonce « douze tours » — si MAX_TURNS bouge, le savoir ment"
    assert_includes founder_user.plain_body, "douze tours"
  end

  # ── Le garde-fou des capacités ─────────────────────────────────────────────

  # LE test de l'issue. Tout identifiant en minuscules_soulignées cité dans le
  # corps doit être un outil ou un paramètre réellement déclaré par NovaTools.
  # Le français n'écrit pas avec des underscores : ce qui en porte un est
  # forcément une promesse technique, et une promesse se vérifie.
  test "aucun nom d'outil cité n'est absent des capacités réelles de Nova" do
    sow_seeds

    cites = founder_user.plain_body.scan(/\b[a-z][a-z0-9]*(?:_[a-z0-9]+)+\b/).uniq
    assert_operator cites.size, :>=, 10, "le mode d'emploi doit nommer les outils, pas les paraphraser"

    unknown = cites - actual_capacities
    assert_empty unknown,
      "le skill promet des capacités que Nova n'a pas : #{unknown.join(', ')}"
  end

  test "les outils centraux du parcours sont bien nommés dans le corps" do
    sow_seeds
    body = founder_user.plain_body

    %w[list_projects search_recordings read_document list_event_minutes create_document create_todo
       complete_todo update_todo]
      .each { |tool| assert_includes body, tool }
  end

  # #1130 — la limite d'hier n'est plus une limite. Un savoir qui la décrirait
  # encore ferait refuser à Nova un geste qu'elle a désormais dans les mains :
  # c'est le mensonge inverse de celui que le garde-fou ci-dessus arrête, et il
  # coûte autant.
  test "le corps ne décrit plus « cocher » et « modifier » comme des limites" do
    sow_seeds
    body = founder_user.plain_body

    assert_not_includes body, "cocher ni modifier une tâche déjà créée"
    limits = body.lines.find { |row| row.include?("6. Tes limites") }.to_s
    assert limits.present?, "le point « Tes limites » doit rester une ligne à lui seul"
    assert_not_includes limits, "cocher"
    assert_includes limits, "supprimer quoi que ce soit", "les vraies limites restent dites"
  end

  # ── La portée : deux hubs, un même savoir ─────────────────────────────────

  test "le savoir apparaît dans les compétences chargées de deux hubs distincts" do
    sow_seeds

    [ hubs(:wallonie), hubs(:catalunya) ].each do |hub|
      blob = NovaSkills.load(hub)
      assert_includes blob, "## #{NovaSeedSkills::FONDATEUR}", "absent du hub #{hub.slug}"
      assert_includes blob, "1. La carte.", "corps absent du hub #{hub.slug}"
    end
  end

  private

  # Les noms d'outils ET leurs paramètres : `assignee_email` et `due_on` sont
  # cités par le point « Livrer », et ils se périment exactement comme un nom
  # d'outil.
  def actual_capacities
    definitions = NovaTools.new(hub: hubs(:wallonie)).definitions
    definitions.flat_map { |d| [ d[:name] ] + d.dig(:input_schema, :properties).keys.map(&:to_s) }.uniq
  end
end
