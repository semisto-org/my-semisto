# #1250 — branche la garde de `lib/garde_dump_schema.rb` sur le seul point par
# lequel Rails écrit `db/schema.rb`.
#
# `to_prepare` et non le corps de l'initialiseur : `GardeDumpSchema` vit dans
# `lib/`, donc sous Zeitwerk, et une constante autochargée ne se référence pas
# pendant l'initialisation. `to_prepare` s'exécute à la fin de `initialize!`,
# donc avant toute tâche rake, et `prepend` est idempotent sur un rechargement.
Rails.application.config.to_prepare do
  ActiveRecord::Tasks::DatabaseTasks.singleton_class.prepend(GardeDumpSchema::Interception)
end
