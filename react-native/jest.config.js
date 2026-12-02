// The wrapper is tested against a stand-in for the native module, so no React Native preset is needed.
module.exports = {
  testEnvironment: 'node',
  testMatch: ['<rootDir>/__tests__/**/*.test.ts'],
  transform: { '^.+\.tsx?$': 'babel-jest' },
};
