require "test_helper"
require "rake"

# Bug Michael 2026-07-10 : l'import legacy a rangé le jsonb `expertise` en CHAÎNE
# JSON → un seul tag « ["Design", …] » dans l'annuaire. Couvre l'invariant modèle
# (Member#expertise= normalise toute source) et la tâche de réparation idempotente.
class RepairExpertiseTest < ActiveSupport::TestCase
  setup do
    Terranova2026::Application.load_tasks unless Rake::Task.task_defined?("my_semisto:repair_expertise")
    Rake::Task["my_semisto:repair_expertise"].reenable
  end

  test "le setter normalise toutes les formes vers un tableau de tags propres" do
    m = Member.new
    m.expertise = '["Design", "Permaculture"]'
    assert_equal [ "Design", "Permaculture" ], m.expertise, "chaîne JSON → tableau"
    m.expertise = "[]"
    assert_equal [], m.expertise, "tableau vide stringifié → []"
    m.expertise = "Greffe"
    assert_equal [ "Greffe" ], m.expertise, "chaîne simple → singleton"
    m.expertise = [ " Design ", "", nil, '["Conseil"]' ]
    assert_equal [ "Design", "Conseil" ], m.expertise, "éléments épurés, imbrication décodée"
    m.expertise = nil
    assert_equal [], m.expertise
    m.expertise = "[pas du JSON"
    assert_equal [ "[pas du JSON" ], m.expertise, "JSON invalide → conservé tel quel (pas de perte)"
  end

  test "la tâche répare les fiches stringifiées sans toucher les fiches saines" do
    healthy  = members(:one_member)
    healthy.update!(expertise: [ "Design" ])
    broken = Member.create!(email: "cassee@example.com", name: "Cassée", locale: "fr")
    emptied  = Member.create!(email: "videe@example.com", name: "Vidée", locale: "fr")
    # Reproduire l'état prod EXACT : jsonb de type string, posé hors setter.
    Member.where(id: broken.id).update_all(%q(expertise = '"[\"Design\", \"Forêt comestible\"]"'::jsonb))
    Member.where(id: emptied.id).update_all(%q(expertise = '"[]"'::jsonb))
    assert_equal "string", Member.connection.select_value("SELECT jsonb_typeof(expertise) FROM members WHERE id = #{broken.id}")

    healthy_updated_at = healthy.reload.updated_at
    Rake::Task["my_semisto:repair_expertise"].invoke

    assert_equal [ "Design", "Forêt comestible" ], broken.reload.expertise
    assert_equal [], emptied.reload.expertise
    assert_equal [ "Design" ], healthy.reload.expertise
    assert_equal healthy_updated_at.to_f, healthy.updated_at.to_f, "les fiches saines ne sont pas réécrites"
    assert_equal 0, Member.where("jsonb_typeof(expertise) = 'string'").count
  end
end
