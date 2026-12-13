namespace :bottles do
  namespace :reference do
    desc "Import the hidden reference list of real bottle names: bottles:reference:import[or], [ct], [world] or [all]"
    task :import, [ :source ] => :environment do |_, args|
      importers = { "or" => Bottles::Reference::Oregon, "ct" => Bottles::Reference::Connecticut, "world" => Bottles::Reference::World }
      # Oregon first: the Connecticut import uses its brand names.
      wanted = args[:source].to_s == "all" ? importers.keys : [ args[:source].to_s ]
      abort "Usage: bin/rails 'bottles:reference:import[SOURCE]' where SOURCE is or, ct, world or all" unless wanted.all? { |s| importers.key?(s) }

      wanted.each do |source|
        result = importers.fetch(source).call
        puts "#{ReferenceBottle::SOURCES.fetch(source)}: #{result}"
      rescue Bottles::Reference::Socrata::Error, ActiveRecord::ActiveRecordError => e
        # The importer has logged it. Nothing from this source was half-read:
        # the list is fetched whole before any row is written.
        abort "#{ReferenceBottle::SOURCES.fetch(source)}: import failed, #{e.message}"
      end
      puts "Reference list now holds #{ReferenceBottle.count} names."
    end
  end
end
