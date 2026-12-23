# frozen_string_literal: true

RSpec.describe Legion::Extensions::Lex::Runners::Sync do
  subject(:runner) { described_class }

  let(:nested_runners) do
    { work: { extension_name: 'service_inner', extension_class: 'Legion::Extensions::Service::Inner',
              runner_class: 'Legion::Extensions::Service::Inner::Runners::Work', settings_path: %i[service inner],
              class_methods: { perform: { args: [%i[keyreq event]] } } } }
  end
  let(:root) do
    runners = { check: { runner_class: 'Legion::Extensions::Service::Runners::Check', class_methods: { health: { args: [] } } } }
    double('root', extension_name: 'service', name: 'Legion::Extensions::Service', amqp_prefix: 'lex.service',
                   runners: runners, remote_invocable?: true)
  end
  let(:inner) do
    double('inner', extension_name: 'service_inner', name: 'Legion::Extensions::Service::Inner', amqp_prefix: 'lex.service.inner',
                    runners: nested_runners, remote_invocable?: false)
  end

  before do
    allow(runner).to receive(:data_connected?).and_return(true)
    entries = [
      { gem_name: 'lex-service', tool_components: [root, inner] },
      { gem_name: 'lex-stopped', tool_components: [double('inactive')] }
    ]
    allow(Legion::Extensions).to receive(:find_extensions).and_return(entries)
    allow(Legion::Extensions).to receive(:extension_handle).with('lex-service').and_return(double(dispatchable?: true))
    allow(Legion::Extensions).to receive(:extension_handle).with('lex-stopped').and_return(double(dispatchable?: false))
  end

  it 'reports a disconnected database without performing registration' do
    allow(runner).to receive(:data_connected?).and_return(false)
    expect(runner.sync).to eq(success: false, reason: 'legion-data not connected')
    expect(Legion::Data::Model::Extension.count).to eq 0
  end

  it 'reconciles loaded roots and nested components, skipping stopped owners' do
    expect(runner.sync).to eq(success: true, synced: 2, created: 2, updated: 0)
    expect(runner.sync).to eq(success: true, synced: 2, created: 0, updated: 0)
    expect(Legion::Data::Model::Extension.map(:name)).to contain_exactly('service', 'service_inner')
    target = Legion::Data::Model::Runner.first(namespace: nested_runners[:work][:runner_class])
    expect(target.extension.name).to eq 'service_inner'
    expect(target.functions_dataset.first(name: 'perform').remote_invocable).to be(false)
  end

  it 'updates the namespace without enabling a disabled extension or replacing a custom exchange' do
    id = Legion::Data::Model::Extension.insert(name: 'service', namespace: 'Old', active: false, exchange: 'custom')
    expect(runner.sync).to eq(success: true, synced: 2, created: 1, updated: 1)
    expect(runner.sync[:updated]).to eq 0
    expect(Legion::Data::Model::Extension[id].values).to include(namespace: root.name, active: false, exchange: 'custom')
  end

  it 'uses the exact registration metadata prepared by the host' do
    allow(inner).to receive(:remote_invocable?).and_return(true)
    prepared = { work: nested_runners[:work].merge(remote_invocable: false) }
    allow(Legion::Extensions).to receive(:registration_runners).with(component: root).and_return({})
    allow(Legion::Extensions).to receive(:registration_runners).with(component: inner).and_return(prepared)
    expect(runner.sync[:synced]).to eq 1
    expect(Legion::Data::Model::Extension.map(:name)).to eq ['service_inner']
    expect(Legion::Data::Model::Function.first(name: 'perform').remote_invocable).to be(false)
  end

  it 'uses the public list of loaded modules on hosts without component descriptors' do
    allow(Legion::Extensions).to receive(:find_extensions).and_return([{ gem_name: 'lex-service' }])
    allow(Legion::Extensions).to receive(:loaded_extension_modules).and_return([root])
    expect(runner.sync).to eq(success: true, synced: 1, created: 1, updated: 0)
  end

  it 'handles an empty loaded set' do
    allow(Legion::Extensions).to receive(:find_extensions).and_return([])
    expect(runner.sync).to eq(success: true, synced: 0, created: 0, updated: 0)
  end
end
