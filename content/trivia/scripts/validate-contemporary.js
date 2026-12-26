#!/usr/bin/env node
const fs = require('fs');
const path = require('path');
const assert = require('node:assert/strict');

const triviaPath = path.join(__dirname, '..');
const contentPath = path.join(triviaPath, '..');
const read = name => fs.readFileSync(path.join(triviaPath, name), 'utf8').trim().split('\n').map(JSON.parse);
const schema = JSON.parse(fs.readFileSync(path.join(contentPath, 'schemas/trivia-v2.schema.json'), 'utf8'));
const manifest = JSON.parse(fs.readFileSync(path.join(contentPath, 'manifest.json'), 'utf8'));
const expected = manifest.datasets.find(dataset => dataset.game === 'trivia').cardCount;
const cards = read('cards.jsonl');
const facts = read('fact-check-report.jsonl');
const ratings = read('hardness-interest-ratings.jsonl');
const contemporaryLog = read('contemporary-refinement-log.jsonl');
const expansionLog = read('easy-expansion-revision-log.jsonl');
const normalize = value => value.trim().toLowerCase().replace(/\s+/g, ' ');

assert.equal(cards.length, expected);
for (const key of ['cardId', 'canonicalFactId', 'question']) {
  assert.equal(new Set(cards.map(card => normalize(card[key]))).size, expected, key);
}

const hardness = {};
for (const card of cards) {
  assert(schema.required.every(key => key in card), card.cardId);
  assert.match(card.cardId, /^TR-(PROD|REV)-[0-9]{4}$/);
  assert.equal(card.schemaVersion, '2.0.0');
  assert.equal(card.gameType, 'trivia');
  for (const key of ['hardness', 'interest']) {
    assert(Number.isInteger(card[key]) && card[key] >= 1 && card[key] <= 10, card.cardId + ' ' + key);
  }
  for (const key of ['category', 'regionalRelevance']) {
    assert(schema.properties[key].enum.includes(card[key]), card.cardId + ' ' + key);
  }
  for (const key of ['question', 'correctAnswer', 'explanation']) {
    assert(card[key].length > 0 && card[key].length <= schema.properties[key].maxLength, card.cardId + ' ' + key);
  }
  assert.equal(card.distractors.length, 3);
  assert.equal(new Set([card.correctAnswer, ...card.distractors].map(normalize)).size, 4, card.cardId);
  assert(card.estimatedResponseSeconds >= 5 && card.estimatedResponseSeconds <= 35, card.cardId);
  if (card.verification.answerEvidenceStatus !== 'pending') {
    assert(card.sourceReferences.length, card.cardId);
  }
  for (const reference of card.sourceReferences) {
    assert(reference.title && reference.url && reference.retrievedDate && reference.evidence, card.cardId);
    new URL(reference.url);
  }
  hardness[card.hardness] = (hardness[card.hardness] || 0) + 1;
}

const byId = new Map(cards.map(card => [card.cardId, card]));
assert.equal(facts.length, expected);
assert.equal(new Set(facts.map(fact => fact.cardId)).size, expected);
for (const fact of facts) {
  const card = byId.get(fact.cardId);
  assert(card, fact.cardId);
  assert.equal(card.canonicalFactId, fact.canonicalFactId);
  assert.deepEqual(fact.canonicalFactualClaim, {
    question: card.question,
    answer: card.correctAnswer,
    explanation: card.explanation,
  }, fact.cardId);
  assert.equal(fact.answerEvidenceStatus, card.verification.answerEvidenceStatus, fact.cardId);
}
assert.equal(ratings.length, expected);
assert.equal(new Set(ratings.map(rating => rating.cardId)).size, expected);
for (const rating of ratings) {
  const card = byId.get(rating.cardId);
  assert(card, rating.cardId);
  assert.equal(card.hardness, rating.hardness, rating.cardId);
  assert.equal(card.interest, rating.interest, rating.cardId);
}

for (const revision of contemporaryLog) {
  assert(!byId.has(revision.previousCardId));
  const card = byId.get(revision.successorCardId);
  assert.equal(card.canonicalFactId, revision.successorCanonicalFactId);
  assert(card.sourceReferences.length);
}
for (const revision of expansionLog) {
  const card = byId.get(revision.successorCardId);
  assert.equal(card.canonicalFactId, revision.successorCanonicalFactId);
  assert.equal(card.question, revision.replacementQuestion);
  assert.equal(card.correctAnswer, revision.replacementAnswer);
  if (revision.previousCardId !== revision.successorCardId) {
    assert(!byId.has(revision.previousCardId));
  }
}

const added = cards.filter(card => card.tags.includes('easy-expansion'));
assert.equal(added.length, 200);
assert(added.every(card => card.hardness <= 3));
const addedCategories = {};
for (const card of added) {
  addedCategories[card.productionCategory] = (addedCategories[card.productionCategory] || 0) + 1;
}
assert.equal(Object.keys(addedCategories).length, 10);
assert(Object.values(addedCategories).every(count => count === 20));
assert.equal(cards.filter(card => card.hardness <= 3).length, 491);

console.log(JSON.stringify({
  cards: cards.length,
  easy: cards.filter(card => card.hardness <= 3).length,
  newCards: added.length,
  newCategories: addedCategories,
  hardness,
  structuralChecks: 'passed',
  releaseReady: manifest.releaseReady,
}, null, 2));
