const assert = require('node:assert/strict');
const { test } = require('node:test');
const { readEnvironment } = require('../dist/config');
const { errorDiagnostics } = require('../dist/health/database-diagnostics');

test('database diagnostics retain driver codes and exclude raw connection details', () => {
  const failure = Object.assign(new Error('private connection details'), {
    name: 'PrismaClientKnownRequestError',
    code: 'P2010',
    meta: { driverAdapterError: { cause: { originalCode: '57014', message: 'private query' } } },
  });
  assert.deepEqual(errorDiagnostics(failure), {
    kind: 'PrismaClientKnownRequestError', code: 'P2010', databaseCode: '57014',
  });
  assert.equal(errorDiagnostics(Object.assign(failure, { code: 'private/details' })).code, undefined);
});

const fixtureAddress = 'postgresql://index_functional_app:fixture@db:5432/index_logistics_functional_test';
const testConfig = { NODE_ENV: 'test', INDEX_CONTAINER: '1', INDEX_FUNCTIONAL_TEST: '1', DATABASE_URL: fixtureAddress };

test('functional runtime requires the image marker, explicit test mode and the dedicated runtime database', () => {
  assert.equal(readEnvironment(testConfig, 'functional').bindHost, '0.0.0.0');
  for (const config of [
    { ...testConfig, NODE_ENV: 'production' },
    { ...testConfig, INDEX_FUNCTIONAL_TEST: '0' },
    { ...testConfig, INDEX_CONTAINER: '0' },
    { ...testConfig, DATABASE_URL: fixtureAddress.replace('index_logistics_functional_test', 'index_logistics') },
    { ...testConfig, DATABASE_URL: fixtureAddress.replace('index_functional_app', 'index_functional_owner') },
    { ...testConfig, DATABASE_URL: fixtureAddress.replace('@db', '@external.example.test') },
  ]) assert.throws(() => readEnvironment(config, 'functional'));
  assert.throws(() => readEnvironment(testConfig, 'production'));
  assert.throws(() => readEnvironment(testConfig, ''));
  assert.throws(() => readEnvironment({ ...testConfig, INDEX_CONTAINER: '0' }, ''));
  assert.throws(() => readEnvironment({ ...testConfig, NODE_ENV: 'test', INDEX_CONTAINER: '0' }, 'production'));
  assert.equal(readEnvironment({ NODE_ENV: 'production', INDEX_CONTAINER: '1', DATABASE_URL: fixtureAddress }, 'production').development, false);
});

test('all functional payment and external notification flags fail closed', () => {
  for (const key of ['M7_PAYMOB_SANDBOX', 'M7_NATIVE_SANDBOX', 'M7_DEVICE_REGISTRATION',
    'M7_TEST_DELIVERY', 'M7_TEST_EMAIL', 'M7_TEST_FCM_ACCESS_TOKEN_FILE']) {
    assert.throws(() => readEnvironment({ ...testConfig, [key]: '1' }, 'functional'));
    assert.doesNotThrow(() => readEnvironment({ ...testConfig, [key]: '0' }, 'functional'));
  }
});
test('Mailpit opt-in requires the functional test image and database configuration', () => {
  const config = { ...testConfig, INDEX_FUNCTIONAL_MAILPIT: '1' };
  assert.doesNotThrow(() => readEnvironment(config, 'functional'));
  assert.throws(() => readEnvironment(config, 'production'));
  assert.throws(() => readEnvironment(config, ''));
  assert.throws(() => readEnvironment({ ...config, NODE_ENV: 'production' }, 'functional'));
});
