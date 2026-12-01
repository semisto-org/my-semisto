# T3 Réunions (ISC-828/D9) — le POINT COURANT d'une réunion en cours, avancé à
# la main par un organisateur. Deux colonnes : le point lui-même (FK nullable —
# la plupart du temps il n'y en a pas) et DEPUIS QUAND il est courant, ce qui
# rend le « X min / Y prévues » calculable sans rien stocker d'autre.
# `on_delete: :nullify` : supprimer un point de l'ODJ ne casse jamais la fiche.
class AddCurrentAgendaItemToScheduleEntries < ActiveRecord::Migration[8.1]
  def change
    add_reference :schedule_entries, :current_agenda_item,
                  foreign_key: { to_table: :agenda_items, on_delete: :nullify }
    add_column :schedule_entries, :current_agenda_item_since, :datetime
  end
end
