# 2026-10-07 (Michael) — LES ANIMATEURS D'UNE FORMATION SONT DES CONTACTS.
#
# Ils étaient des Users : on ne pouvait choisir qu'une personne ayant un compte
# Terranova, alors qu'un formateur est le plus souvent extérieur. Trois champs
# portaient ces ids et changent de sens ensemble, puisque l'un se recopie dans
# l'autre (`Project#apply_template!`) :
#
#   - `projects.facilitator_ids`       — les animateurs de la formation ;
#   - `training_types.trainer_ids`     — les formateurs par défaut du type ;
#   - `schedule_entries.facilitator_ids` — les animateurs d'une séance.
#
# Chaque User devient le contact qui le représente dans le hub du champ : lien
# membre d'abord, e-mail ensuite, sinon un contact créé — et rangé dans
# l'annuaire Academy, d'où l'écran propose les animateurs. L'ordre est gardé ;
# un id qui ne désigne plus personne tombe.
#
# À ne jouer QU'UNE FOIS (la migration du même jour) : rejouée, elle lirait des
# ids de contacts comme des ids d'utilisateurs.
class AnimateursEnContacts
  def self.call = new.call

  def call
    Project.where("jsonb_array_length(facilitator_ids) > 0").find_each do |project|
      convertir(project, :facilitator_ids, project.hub)
    end

    TrainingType.where("jsonb_array_length(trainer_ids) > 0").find_each do |type|
      convertir(type, :trainer_ids, type.hub)
    end

    ScheduleEntry.where("jsonb_array_length(facilitator_ids) > 0").find_each do |entry|
      hub = entry.recording&.bucket&.hub
      hub ? convertir(entry, :facilitator_ids, hub) : entry.update_columns(facilitator_ids: [])
    end
  end

  private

  def convertir(record, champ, hub)
    user_ids = Array(record[champ]).map(&:to_i)
    users = User.where(id: user_ids).index_by(&:id)
    contact_ids = user_ids.filter_map { |id| users[id] && Contact.pour_utilisateur!(hub, users[id]).id }.uniq
    record.update_columns(champ => contact_ids)
  end
end
