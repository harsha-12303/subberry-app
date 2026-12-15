
const fs = require('node:fs');
const path = require('node:path');
const firebaseTools = path.join(process.env.APPDATA, 'npm', 'node_modules', 'firebase-tools', 'lib');
const {getGlobalDefaultAccount} = require(path.join(firebaseTools, 'auth.js'));
const {requireAuth} = require(path.join(firebaseTools, 'requireAuth.js'));
const rules = require(path.join(firebaseTools, 'gcp', 'rules.js'));
const project = 'my-first-flutter-app-26c8e';
const releaseId = 'cloud.firestore/subberry-mumbai';
const releaseName = 'projects/' + project + '/releases/' + releaseId;
const active = async () => {
  const current = (await rules.listAllReleases(project)).find(({name}) => name === releaseName);
  if (!current) throw new Error('The named production rules release was not found.');
  return current;
};
async function run() {
  await requireAuth({project, nonInteractive: true, ...getGlobalDefaultAccount()});
  const current = await active();
  if (process.argv[2] === 'read') {
    const files = await rules.getRulesetContent(current.rulesetName);
    if (files.length !== 1 || typeof files[0].content !== 'string') throw new Error('Unexpected production rules sources.');
    fs.writeFileSync('before.rules', files[0].content);
    fs.writeFileSync('before.json', JSON.stringify({rulesetName: current.rulesetName, filename: files[0].name}));
    console.log('Fetched ' + current.name + ' (' + current.rulesetName.split('/').at(-1) + ')');
    return;
  }
  if (process.argv[2] !== 'deploy') throw new Error('Unknown command.');
  const before = JSON.parse(fs.readFileSync('before.json', 'utf8'));
  if (current.rulesetName !== before.rulesetName) throw new Error('The live rules changed after review.');
  const content = fs.readFileSync('merged.rules', 'utf8');
  const files = [{name: before.filename, content}];
  const preflight = await rules.testRuleset(project, files);
  const errors = (preflight.body.issues || []).filter(issue => issue.severity === 'ERROR');
  if (preflight.status !== 200 || errors.length) {
    for (const error of errors) console.error(error.description);
    throw new Error('Firebase could not compile the merged rules.');
  }
  const next = await rules.createRuleset(
    project, files, 'firestore.googleapis.com/projects/720531210280/databases/subberry-mumbai',
  );
  if ((await active()).rulesetName !== before.rulesetName) throw new Error('The live rules changed before release.');
  await rules.updateRelease(project, next, releaseId);
  const deployed = await active();
  if (deployed.rulesetName !== next) throw new Error('Could not verify the active production rules release.');
  const live = await rules.getRulesetContent(next);
  if (live[0].content !== content) throw new Error('The live rules do not match the reviewed source.');
  console.log('Verified ' + deployed.name + ' (' + next.split('/').at(-1) + ')');
}
run().catch(error => { console.error(error.message); process.exitCode = 1; });

