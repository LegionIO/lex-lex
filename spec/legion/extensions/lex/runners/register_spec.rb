# frozen_string_literal: true

RSpec.describe Legion::Extensions::Lex::Runners::Register do
  subject(:runner) { described_class }

  describe '#save' do
    let(:opts) do
      {
        request: {
          extension_name:  'http',
          extension_class: 'Legion::Extensions::Http',
          runner_class:    'Legion::Extensions::Http::Runners::Request',
          class_methods:   {
            get:  { args: [%i[keyreq url], %i[key timeout]] },
            post: { args: [%i[keyreq url], %i[keyreq body]] }
          }
        },
        health:  {
          extension_name:  'http',
          extension_class: 'Legion::Extensions::Http',
          runner_class:    'Legion::Extensions::Http::Runners::Health',
          class_methods:   {
            check: { args: [%i[keyreq endpoint]] }
          }
        }
      }
    end

    it 'creates extension, runners, and functions' do
      result = runner.save(opts: opts)
      expect(result[:success]).to be true
      expect(result[:extension_id]).to be_a(Integer)
      expect(result[:runners]).to eq 2
      expect(result[:functions]).to eq 3
    end

    it 'creates only one extension record' do
      runner.save(opts: opts)
      expect(Legion::Data::Model::Extension.count).to eq 1
      expect(Legion::Data::Model::Extension.first.values[:name]).to eq 'http'
    end

    it 'creates runner records for each runner' do
      runner.save(opts: opts)
      names = Legion::Data::Model::Runner.map(:name)
      expect(names).to contain_exactly('request', 'health')
    end

    it 'creates function records for each method' do
      runner.save(opts: opts)
      names = Legion::Data::Model::Function.map(:name)
      expect(names).to contain_exactly('get', 'post', 'check')
    end

    it 'returns failure for nil opts' do
      result = runner.save(opts: nil)
      expect(result[:success]).to be false
    end

    it 'returns failure for empty opts' do
      result = runner.save(opts: {})
      expect(result[:success]).to be false
    end

    it 'skips non-hash runner values' do
      result = runner.save(opts: { task_id: 123, request: opts[:request] })
      expect(result[:success]).to be true
      expect(result[:runners]).to eq 1
    end

    it 'handles runners with nil class_methods gracefully' do
      simple_opts = {
        request: {
          extension_name:  'http',
          extension_class: 'Legion::Extensions::Http',
          runner_class:    'Legion::Extensions::Http::Runners::Request',
          class_methods:   nil
        }
      }
      result = runner.save(opts: simple_opts)
      expect(result[:success]).to be true
      expect(result[:functions]).to eq 0
    end

    it 'is idempotent - re-registering updates instead of duplicating' do
      runner.save(opts: opts)
      runner.save(opts: opts)
      expect(Legion::Data::Model::Extension.count).to eq 1
      expect(Legion::Data::Model::Runner.count).to eq 2
      expect(Legion::Data::Model::Function.count).to eq 3
    end

    it 'keeps the single-extension result for a one-element array' do
      result = runner.save(opts: opts)
      expect(runner.save(opts: [opts])).to eq(result)
    end

    let(:component) do
      {
        request: {
          extension_name: 'service_nested', extension_class: 'Legion::Extensions::Service::Nested',
          settings_path: %i[service nested], runner_name: 'request',
          routing_key: 'lex.service.nested.runners.request',
          runner_class: 'Legion::Extensions::Service::Nested::Runners::Request',
          class_methods: { get: { args: [%i[keyreq path], %i[keyrest **]] }, ping: { args: [], remote_invocable: false } }
        }
      }
    end

    let(:native_registration) do
      {
        request: component.fetch(:request).merge(
          remote_invocable: true,
          class_methods:    {
            get:  { args: [%i[keyreq path], %i[keyrest **]], remote_invocable: true },
            ping: { args: [], remote_invocable: false }
          }
        )
      }
    end

    it 'preserves the name exchange for a legacy builder hash even when it supplies a settings path' do
      component[:request].delete(:routing_key)
      [component, [component]].each do |payload|
        result = runner.save(opts: Legion::JSON.load(Legion::JSON.dump(payload)))
        expect(result[:success]).to be(true)
        record = Legion::Data::Model::Runner.first
        expect(record.extension.exchange).to eq 'service_nested'
        expect(record.queue).to eq 'request'
        expect(record.routing_key).to be_nil
      end
    end

    it 'keeps existing bound destinations on a later metadata-free registration' do
      component[:request][:exchange] = 'task'
      runner.save(opts: component)
      runner.save(opts: [component.transform_values { |info| info.except(:exchange, :routing_key) }])
      record = Legion::Data::Model::Runner.first
      expect(record.extension.exchange).to eq 'task'
      expect(record.routing_key).to eq 'lex.service.nested.runners.request'
    end

    it 'replaces a generated route when the host confirms a catalog binding' do
      runner.save(opts: component)
      id = Legion::Data::Model::Runner.first.id
      component[:request].merge!(exchange: 'service_nested', routing_key: 'service_nested.request')
      runner.save(opts: component)
      record = Legion::Data::Model::Runner[id]
      expect(record.extension.exchange).to eq 'service_nested'
      expect(record.routing_key).to eq 'service_nested.request'

      component[:request].delete(:exchange)
      component[:request][:routing_key] = 'lex.service.nested.runners.request'
      runner.save(opts: component)
      restored = Legion::Data::Model::Runner[id]
      expect(restored.extension.exchange).to eq 'lex.service.nested'
      expect(restored.routing_key).to eq 'lex.service.nested.runners.request'
    end

    it 'round-trips a boot batch and resolves runner and function IDs by the task engine lookup keys' do
      batch = Legion::JSON.load(Legion::JSON.dump([{}, opts, component]))
      2.times do
        expect(runner.save(opts: batch, correlation_id: 'example')).to eq(success: true, extensions: 2, runners: 3, functions: 5)
      end
      target = Legion::Data::Model::Runner.where(namespace: component[:request][:runner_class]).first
      expect(target.extension.exchange).to eq 'lex.service.nested'
      expect(target.routing_key).to eq 'lex.service.nested.runners.request'
      function = Legion::Data::Model::Function.where(runner_id: target.id, name: 'get').first
      expect(Legion::JSON.load(function.args)).to eq(path: 'keyreq')
      expect(target.functions_dataset.first(name: 'ping').remote_invocable).to be(false)
      expect(Legion::Data::Model::Function.count).to eq 5
    end

    it 'retains nested registration policy after reopening the Data connection' do
      models = [Legion::Data::Model::Extension, Legion::Data::Model::Runner, Legion::Data::Model::Function]
      original_connection = Legion::Data::Connection.sequel
      original_model_database = Sequel::Model.db
      original_datasets = models.to_h { |model| [model, model.dataset] }
      database = nil
      replacement = nil

      begin
        Dir.mktmpdir('lex-lex-registration-') do |directory|
          path = File.join(directory, 'registration.sqlite3')
          database = Sequel.sqlite(path, keep_reference: false)
          migrations = File.join(Gem.loaded_specs.fetch('legion-data').full_gem_path, 'lib/legion/data/migrations')
          Sequel::Migrator.run(database, migrations, target: 6)
          Sequel::Migrator.run(database, migrations, current: 48, target: 50)
          Sequel::Migrator.run(database, migrations, current: 56, target: 57)

          models.each do |model|
            cached_model = Class.new(model)
            cached_model.plugin :static_cache
            cached_model.set_dataset(database.dataset.clone(original_datasets.fetch(model).opts))
            stub_const(model.name, cached_model)
          end
          Legion::Data::Connection.sequel = database
          Sequel::Model.db = database

          batch = Legion::JSON.load(Legion::JSON.dump([opts, native_registration]))
          2.times do
            expect(runner.save(opts: batch)).to eq(success: true, extensions: 2, runners: 3, functions: 5)
          end

          extension_model = Legion::Data::Model::Extension
          runner_model = Legion::Data::Model::Runner
          function_model = Legion::Data::Model::Function
          ordinary_extension = extension_model.where(namespace: 'Legion::Extensions::Http').first
          ordinary_runner = runner_model.where(extension_id: ordinary_extension.id, name: 'request').first
          ordinary_function = function_model.where(runner_id: ordinary_runner.id, name: 'get').first
          nested_extension = extension_model.where(namespace: component[:request][:extension_class]).first
          nested_runner = runner_model.where(extension_id: nested_extension.id, name: 'request').first
          nested_get = function_model.where(runner_id: nested_runner.id, name: 'get').first
          nested_ping = function_model.where(runner_id: nested_runner.id, name: 'ping').first
          ids = [ordinary_extension.id, ordinary_runner.id, ordinary_function.id,
                 nested_extension.id, nested_runner.id, nested_get.id, nested_ping.id]

          function_model.where(id: ordinary_function.id).update(active: false)
          runner_model.where(id: ordinary_runner.id).update(queue: 'custom', routing_key: 'custom.route')
          Legion::Data.reload_static_cache

          database.disconnect
          database = nil
          replacement = Sequel.sqlite(path, keep_reference: false)
          Legion::Data::Connection.sequel = replacement
          Sequel::Model.db = replacement
          models.each do |model|
            Legion::Data::Model.const_get(model.name.split('::').last, false).set_dataset(
              replacement.dataset.clone(original_datasets.fetch(model).opts)
            )
          end
          Legion::Data.reload_static_cache

          expect(replacement).to receive(:transaction).at_least(:once).and_call_original
          expect(runner.save(opts: batch)).to eq(success: true, extensions: 2, runners: 3, functions: 5)
          expect(models.map { |model| Legion::Data::Model.const_get(model.name.split('::').last, false).dataset.db })
            .to all(be(replacement))

          ordinary_extension = extension_model.where(namespace: 'Legion::Extensions::Http').first
          ordinary_runner = runner_model.where(extension_id: ordinary_extension.id, name: 'request').first
          ordinary_function = function_model.where(runner_id: ordinary_runner.id, name: 'get').first
          nested_extension = extension_model.where(namespace: component[:request][:extension_class]).first
          nested_runner = runner_model.where(extension_id: nested_extension.id, name: 'request').first
          nested_get = function_model.where(runner_id: nested_runner.id, name: 'get').first
          nested_ping = function_model.where(runner_id: nested_runner.id, name: 'ping').first

          expect([ordinary_extension.id, ordinary_runner.id, ordinary_function.id,
                  nested_extension.id, nested_runner.id, nested_get.id, nested_ping.id]).to eq(ids)
          expect([extension_model.count, runner_model.count, function_model.count]).to eq([2, 3, 5])
          expect(ordinary_extension.exchange).to eq('http')
          expect(ordinary_runner.values).to include(queue: 'custom', routing_key: 'custom.route')
          expect(ordinary_function.active).to be(false)
          expect(nested_extension.exchange).to eq('lex.service.nested')
          expect(nested_runner.routing_key).to eq('lex.service.nested.runners.request')
          expect(Legion::JSON.load(nested_get.args)).to eq(path: 'keyreq')
          expect(nested_ping.remote_invocable).to be(false)
        end
      ensure
        database&.disconnect
        replacement&.disconnect
        Legion::Data::Connection.sequel = original_connection
        Sequel::Model.db = original_model_database
        models.each { |model| model.set_dataset(original_datasets.fetch(model)) }
      end
    end

    it 'preserves operator choices on repeated registration' do
      runner.save(opts: component)
      Legion::Data::Model::Extension.first.update(active: false, exchange: 'custom')
      Legion::Data::Model::Runner.first.update(active: false, queue: 'custom', routing_key: 'custom.route')
      Legion::Data::Model::Function.first(name: 'get').update(active: false, remote_invocable: false)
      runner.save(opts: component)
      expect(Legion::Data::Model::Extension.first.values).to include(active: false, exchange: 'custom')
      expect(Legion::Data::Model::Runner.first.values).to include(active: false, queue: 'custom', routing_key: 'custom.route')
      expect(Legion::Data::Model::Function.first(name: 'get').values).to include(active: false, remote_invocable: false)
    end

    context 'when an admitted local subscription returns after a disabled registration' do
      let(:local_runner) { double(definition_for: nil) }
      let(:loaded_component) do
        double(name: component[:request][:extension_class], remote_invocable?: true,
               runners: { request: { runner_module: local_runner } })
      end

      before do
        runner.save(opts: { request: component[:request].merge(remote_invocable: false, routing_key: nil) })
        allow(Legion::Extensions::Lex::Helpers::Registration).to receive(:loaded_components).and_return([loaded_component])
        allow(Legion::Extensions).to receive(:registration_runners).with(component: loaded_component).and_return(native_registration)
      end

      it 'restores the same active function and route without enabling a declared local-only method' do
        original = Legion::Data::Model::Function.first(name: 'get')
        original_id = original.id
        expect(original.remote_invocable).to be(false)

        expect(runner.save(opts: Legion::JSON.load(Legion::JSON.dump(native_registration)))[:success]).to be(true)
        restored = Legion::Data::Model::Function.where(id: original_id).first
        expect(restored.values).to include(active: true, remote_invocable: true)
        expect(restored.runner.routing_key).to eq(native_registration[:request][:routing_key])
        expect(Legion::Data::Model::Function.first(name: 'ping').remote_invocable).to be(false)
        expect(Legion::Data::Model::Function.count).to eq(2)
      end

      it 'does not let a remote descriptor restore availability without a loaded owner' do
        allow(Legion::Extensions::Lex::Helpers::Registration).to receive(:loaded_components).and_return([])
        runner.save(opts: native_registration)
        expect(Legion::Data::Model::Function.first(name: 'get').remote_invocable).to be(false)
      end

      it 'does not restore a method that the loaded host still declares local-only' do
        denied = Marshal.load(Marshal.dump(native_registration))
        denied[:request][:class_methods][:get][:remote_invocable] = false
        allow(Legion::Extensions).to receive(:registration_runners).with(component: loaded_component).and_return(denied)

        runner.save(opts: native_registration)
        expect(Legion::Data::Model::Function.first(name: 'get').remote_invocable).to be(false)
      end

      [Legion::Data::Model::Extension, Legion::Data::Model::Runner, Legion::Data::Model::Function].each do |model|
        it "preserves an operator-disabled #{model.name.split('::').last.downcase}" do
          model.dataset.update(active: false)
          runner.save(opts: native_registration)
          expect(model.first.active).to be(false)
          expect(Legion::Data::Model::Function.first(name: 'get').remote_invocable).to be(false)
        end
      end

      it 'preserves a custom destination and does not claim it is the admitted local subscription' do
        Legion::Data::Model::Runner.dataset.update(queue: 'custom', routing_key: 'custom.route')
        runner.save(opts: native_registration)
        expect(Legion::Data::Model::Runner.first.values).to include(queue: 'custom', routing_key: 'custom.route')
        expect(Legion::Data::Model::Function.first(name: 'get').remote_invocable).to be(false)
      end
    end

    it 'updates an inferred exchange in place without changing the component routing prefix' do
      runner.save(opts: component)
      id = Legion::Data::Model::Runner.first.id
      component[:request][:exchange] = 'task'
      runner.save(opts: component)
      record = Legion::Data::Model::Runner[id]
      expect(record.extension.exchange).to eq 'task'
      expect(record.routing_key).to eq 'lex.service.nested.runners.request'
    end

    it 'stores an explicit subscription prefix, including when the exchange differs from the component' do
      component[:request].merge!(exchange: 'task', routing_key: 'lex.service.nested.runners.request')
      runner.save(opts: component)
      record = Legion::Data::Model::Runner.first
      expect(record.extension.exchange).to eq 'task'
      expect(record.routing_key).to eq 'lex.service.nested.runners.request'
      component[:request][:remote_invocable] = false
      runner.save(opts: component)
      expect(record.refresh.routing_key).to be_nil
      expect(record.functions_dataset.map(:remote_invocable)).to eq [false, false]
    end

    it 'preserves a manually configured exchange and queue without adding a new route' do
      id = Legion::Data::Model::Extension.insert(name: 'service_nested', namespace: component[:request][:extension_class], exchange: 'manual')
      Legion::Data::Model::Runner.insert(extension_id: id, name: 'request', queue: 'legacy')
      component[:request].merge!(exchange: 'task', routing_key: 'lex.service.nested.runners.request')
      runner.save(opts: component)
      expect(Legion::Data::Model::Extension[id].exchange).to eq 'manual'
      expect(Legion::Data::Model::Runner.first.values).to include(queue: 'legacy', routing_key: nil)
    end

    it 'rejects invalid or inconsistent exchange details without writing' do
      opts[:health][:exchange] = 'other'
      expect(runner.save(opts: opts)[:success]).to be(false)
      component[:request][:exchange] = '  '
      expect(runner.save(opts: component)[:success]).to be(false)
      component[:request].merge!(exchange: 'task', routing_key: [])
      expect(runner.save(opts: component)[:success]).to be(false)
      expect(Legion::Data::Model::Extension.count).to eq 0
    end

    it 'does not make local-only runners remotely invocable' do
      component[:request][:remote_invocable] = false
      runner.save(opts: component)
      expect(Legion::Data::Model::Function.map(:remote_invocable)).to eq [false, false]
      expect(Legion::Data::Model::Runner.first.routing_key).to be_nil
    end

    it 'keeps a literal actor without a generated route and retires its earlier generated prefix' do
      runner.save(opts: component)
      component[:request][:routing_key] = nil
      runner.save(opts: component)
      expect(Legion::Data::Model::Runner.first.routing_key).to be_nil
    end

    it 'bounds insert batches and leaves unchanged rows untouched' do
      component[:request][:class_methods] = 7.times.to_h { |n| [:"perform_#{n}", { args: [%i[keyreq value]] }] }
      allow(Legion::Extensions::Lex).to receive(:default_settings).and_return(registration_batch_size: 3)
      allow(Legion::Data::Model::Function).to receive(:multi_insert).and_call_original
      2.times { expect(runner.save(opts: component)[:functions]).to eq 7 }
      expect(Legion::Data::Model::Function).to have_received(:multi_insert).exactly(3).times
      expect(Legion::Data::Model::Function.count).to eq 7
    end

    it 'rolls back an interrupted batch and accepts the same payload after restart' do
      allow(Legion::Extensions).to receive(:dispatch_allowed?).with('lex').and_return(true, true, false)
      expect(runner.save(opts: [opts, component])).to eq(success: false, reason: 'registration cancelled')
      expect(Legion::Data::Model::Extension.count).to eq 0
      allow(Legion::Extensions).to receive(:dispatch_allowed?).with('lex').and_return(true)
      expect(runner.save(opts: [opts, component])).to eq(success: true, extensions: 2, runners: 3, functions: 5)
    end

    it 'reconciles concurrent inserts by retrying the transaction with a fresh snapshot' do
      attempts = 0
      allow(Legion::Data::Model::Runner).to receive(:multi_insert).and_wrap_original do |original, *args|
        attempts += 1
        raise Sequel::UniqueConstraintViolation if attempts == 1

        original.call(*args)
      end
      expect(runner.save(opts: [opts, component])).to eq(success: true, extensions: 2, runners: 3, functions: 5)
      expect(Legion::Data::Model::Extension.count).to eq 2
    end

    it 'rejects invalid or mixed descriptors before writing a partial catalog' do
      [[], [{}], [opts, false], [opts, { bad: {} }], [opts, opts.merge(other: component[:request])],
       [{ request: opts[:request].merge(runner_class: component[:request][:runner_class]) }]].each do |invalid|
        expect(runner.save(opts: invalid)[:success]).to be(false)
      end
      expect(Legion::Data::Model::Extension.count).to eq 0
    end

    it 'rejects malformed method details even after a valid runner in a single extension' do
      [nil, 'bad', { args: false }, { args: ['value'] }, { args: [[:keyreq, {}]] }].each do |details|
        opts[:health][:class_methods][:check] = details
        expect(runner.save(opts: opts)).to eq(success: false, reason: 'invalid registration')
      end
      expect(Legion::Data::Model::Extension.count).to eq 0
    end

    it 'rejects a registration batch that would overwrite another extension namespace' do
      component[:request][:extension_name] = 'http'
      expect(runner.save(opts: [opts, component])).to eq(success: false, reason: 'conflicting namespaces')
      expect(Legion::Data::Model::Extension.count).to eq 0
    end

    it 'validates the configured batch size before writing' do
      [0, -1, nil, '3', 2.5].each do |invalid|
        allow(Legion::Extensions::Lex).to receive(:default_settings).and_return(registration_batch_size: invalid)
        expect { runner.save(opts: opts) }.to raise_error(ArgumentError, /registration_batch_size/)
      end
      expect(Legion::Data::Model::Extension.count).to eq 0
    end

    it 'propagates failures and rolls back previously written rows' do
      allow(Legion::Data::Model::Function).to receive(:multi_insert).and_raise(Sequel::DatabaseError, 'failed write')
      expect { runner.save(opts: [opts, component]) }.to raise_error(Sequel::DatabaseError, 'failed write')
      expect(Legion::Data::Model::Extension.count).to eq 0
      expect(Legion::Data::Model::Runner.count).to eq 0
    end

    context 'when the optional static cache predates a migration' do
      before do
        [Legion::Data::Model::Extension, Legion::Data::Model::Runner, Legion::Data::Model::Function].each do |model|
          cached = Class.new(model)
          cached.plugin :static_cache
          stub_const(model.name, cached)
        end
      end

      it 'uses the migrated row on the first delivery, then updates frozen entries in place by ID' do
        id = Legion::Data::Model::Extension.insert(name: 'http', namespace: 'Legion::Extensions::Http')
        expect(Legion::Data::Model::Extension[id]).to be_nil
        expect(runner.save(opts: [opts, component])[:success]).to be(true)
        expect(Legion::Data::Model::Extension[id]).to be_frozen
        target = Legion::Data::Model::Runner.first(extension_id: id, name: 'request')
        function = Legion::Data::Model::Function.first(runner_id: target.id, name: 'get')
        opts[:request][:class_methods][:get][:args] = [%i[keyreq origin]]
        expect(runner.save(opts: opts)[:extension_id]).to eq(id)
        expect(Legion::JSON.load(Legion::Data::Model::Function[function.id].args)).to eq(origin: 'keyreq')
        expect(Legion::Data::Model::Extension.count).to eq 2
        expect(Legion::Data::Model::Runner.count).to eq 3
        expect(Legion::Data::Model::Function.count).to eq 5
      end

      it 'allows CRUD on frozen and stale records' do
        runner.save(opts: opts)
        extension = Legion::Data::Model::Extension.first
        request = Legion::Data::Model::Runner.first(name: 'request')
        function = Legion::Data::Model::Function.first(runner_id: request.id)
        expect(Legion::Extensions::Lex::Runners::Extension.update(extension_id: extension.id, uri: 'changed')[:changed]).to be(true)
        expect(Legion::Extensions::Lex::Runners::Runner.update(runner_id: request.id, uri: 'changed')[:changed]).to be(true)
        expect(Legion::Extensions::Lex::Runners::Function.update(function_id: function.id, active: false)[:changed]).to be(true)
        expect(Legion::Data::Model::Function[function.id].active).to be(false)
        expect(Legion::Extensions::Lex::Runners::Extension.delete(extension_id: extension.id)[:success]).to be(true)
        expect(Legion::Data::Model::Function.count).to eq 0
      end
    end
  end
end
