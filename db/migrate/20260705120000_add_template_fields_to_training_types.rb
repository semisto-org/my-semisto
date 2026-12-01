# Phase 6b (parité Academy, inc. 1) — le type d'activité devient un GABARIT riche,
# comme le legacy `academy_training_types`. Au-delà de nom/description/couleur :
#   - checklist_template : items de checklist pré-remplis sur une nouvelle activité
#   - task_templates     : tâches pré-créées
#   - default_categories : catégories participant par défaut [{label, price_cents, deposit_cents, max_spots}]
#   - default_packs      : packs par défaut [{name, price_cents, deposit_cents}]
#   - trainer_ids        : formateurs par défaut (ids User du hub)
#   - photo_gallery      : galerie d'illustration (URLs)
# Tout en jsonb (comme le legacy). Aucune scorie d'intégration.
class AddTemplateFieldsToTrainingTypes < ActiveRecord::Migration[8.1]
  def change
    change_table :training_types, bulk: true do |t|
      t.jsonb :checklist_template, default: [], null: false
      t.jsonb :task_templates,     default: [], null: false
      t.jsonb :default_categories, default: [], null: false
      t.jsonb :default_packs,      default: [], null: false
      t.jsonb :trainer_ids,        default: [], null: false
      t.jsonb :photo_gallery,      default: [], null: false
    end
  end
end
