class AddGrowthFieldsToPlants < ActiveRecord::Migration[8.1]
  def change
    # 7b.4-V1.x T5 (ISC-523, PRD §8) — les deux données qui manquaient à Planto
    # pour faire pousser le jardin dans le temps : combien d'années jusqu'à la
    # taille adulte, et à partir de quelle année ça produit.
    #
    # `plant_varieties.maturity` existe déjà mais c'est une CHAÎNE LIBRE qui parle
    # de saison de récolte (« octobre-novembre », « mi-saison ») — jamais d'un
    # nombre d'années. On ne la réinterprète pas : on ajoute du numérique à côté.
    add_column :plant_species, :maturity_years, :integer
    add_column :plant_species, :production_start_year, :integer
    # Surcharge par variété (un cultivar nain mûrit plus vite que son espèce).
    add_column :plant_varieties, :maturity_years, :integer
    add_column :plant_varieties, :production_start_year, :integer
  end
end
