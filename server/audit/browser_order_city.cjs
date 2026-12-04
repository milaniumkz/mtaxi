// Run from the isolated browser controller with a passenger without an active order.
const assert = require('node:assert/strict');

module.exports = async function verifyOrderCity(page, expectedCity) {
  assert.equal(new URL(page.url()).origin, 'http://127.0.0.1:18665');
  const button = (name, parent = page) =>
    parent.getByRole('button', { name, exact: true });
  await button('Поездка').click();
  const destination = page.getByRole('textbox', { name: 'Куда', exact: true });
  await destination.click();
  await page.keyboard.type('Test 20');
  await page.keyboard.press('Enter');
  await page.getByText('Ориентир по стоимости', { exact: false }).waitFor();
  await button('Готово').click();
  await button('Заказать').click();
  const responsePromise = page.waitForResponse(response => {
    const url = new URL(response.url());
    return ['127.0.0.1', 'localhost'].includes(url.hostname) &&
      url.pathname === '/call/createPassengerOrder' &&
      response.request().method() === 'POST';
  });
  await button('Искать водителя').click();
  const response = await responsePromise;
  const { city } = response.request().postDataJSON();
  assert.equal((await response.json()).success, true);
  try {
    assert.equal(city, expectedCity);
  } finally {
    await button('Отменить заказ').click();
    await button('Отменить заказ', page.getByRole('alertdialog')).click();
  }
  return { city };
};
