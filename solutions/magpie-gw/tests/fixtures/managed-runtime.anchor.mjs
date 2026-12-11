export async function admit(call, session, model) {
    const provider = model.slice(0, model.indexOf('/'));
    const [models, accounts] = await Promise.all([
      (await call('channels/rpc', { method: 'model.list', payload: { provider } })).json(),
      (await call('channels/rpc', { method: 'account.list', payload: { provider } })).json(),
    ]);
    const rows = models?.value?.models ?? [];
    return accounts?.value?.accounts?.some(account => account.enabled !== false) === true
      && rows.some(row => row.id === model && !row.disabled && !row.dead);
}
