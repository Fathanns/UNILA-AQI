// Antrean promise untuk memastikan hanya satu siklus service berjalan pada satu waktu.

let chain = Promise.resolve();

function runExclusive(fn) {
  const run = chain.then(fn, fn);
  // Serap rejection pada chain berikutnya agar satu kegagalan tidak menghentikan pemanggil lain.
  chain = run.then(
    () => undefined,
    () => undefined
  );
  return run;
}

module.exports = { runExclusive };