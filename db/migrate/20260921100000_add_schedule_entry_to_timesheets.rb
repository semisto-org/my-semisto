class AddScheduleEntryToTimesheets < ActiveRecord::Migration[8.1]
  # ISC-1448 — LA LIGNE D'HEURES SAIT DE QUELLE RÉUNION ELLE VIENT.
  #
  # Jusqu'ici, les lignes pointées en lot depuis la page d'une réunion ne se
  # retrouvaient que par (projet, jour, note) : au premier CA mené avec le
  # gestionnaire de réunions, Michael a tapé « 2 » dans les km en croyant saisir
  # des heures, et rien ne permettait de rouvrir LE lot pour le corriger — la
  # note pouvait avoir été changée, la même journée porter deux réunions.
  #
  # Nullable et `on_delete: :nullify` : une ligne d'heures est du travail réel,
  # elle survit à la réunion qui l'a fait naître. Les lignes du tiroir et de
  # l'import legacy restent à NULL ; celles pointées avant cette colonne se
  # retrouvent encore par l'ancien repli (projet, jour, note), puis s'y
  # rattachent à la première correction.
  def change
    add_reference :timesheets, :schedule_entry, null: true, index: true,
                  foreign_key: { on_delete: :nullify }
  end
end
