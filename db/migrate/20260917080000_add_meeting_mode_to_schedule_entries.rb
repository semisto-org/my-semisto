# ISC-1253 (#1255) — LE MODE RÉUNION, une case qu'on active.
#
# Un événement du calendrier n'est pas toujours une réunion : il y a aussi les
# visites de terrain, les journées de travail à la pépinière, les team
# buildings. Sur une journée de plantation, l'ordre du jour, « Démarrer la
# réunion », le mur de projection et le compte rendu sont six affordances qui ne
# veulent rien dire et qui noient les trois qui comptent.
#
# Le défaut est `true`, et il fait d'une pierre deux coups : les 500+ événements
# déjà là gardent EXACTEMENT le comportement d'aujourd'hui (arbitrage Michael,
# 2026-09-16 : « tous marqués Réunion », aucune déduction sur l'historique), et
# un événement composé sans rien préciser — API, import Google, occurrence de
# série — reste une réunion.
#
# `null: false` : l'absence de mode n'est pas un état. Une colonne à trois
# valeurs ferait trois branches à l'écran là où la question est binaire.
class AddMeetingModeToScheduleEntries < ActiveRecord::Migration[8.1]
  def change
    add_column :schedule_entries, :meeting_mode, :boolean, default: true, null: false
  end
end
