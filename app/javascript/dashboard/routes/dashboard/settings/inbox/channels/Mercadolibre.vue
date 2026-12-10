<script setup>
import { ref, computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import mercadolibreClient from 'dashboard/api/channel/mercadolibreClient';
import Button from 'dashboard/components-next/button/Button.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import RadioCard from 'dashboard/components-next/radioCard/RadioCard.vue';

const { t } = useI18n();

const siteId = ref('MLA');
const flow = ref('pre_sale');
const isRequestingAuthorization = ref(false);
const errorMessage = ref('');

const sites = computed(() => [
  { value: 'MLA', label: t('INBOX_MGMT.ADD.MERCADOLIBRE.SITES.MLA') },
  { value: 'MLB', label: t('INBOX_MGMT.ADD.MERCADOLIBRE.SITES.MLB') },
  { value: 'MLM', label: t('INBOX_MGMT.ADD.MERCADOLIBRE.SITES.MLM') },
  { value: 'MLC', label: t('INBOX_MGMT.ADD.MERCADOLIBRE.SITES.MLC') },
  { value: 'MCO', label: t('INBOX_MGMT.ADD.MERCADOLIBRE.SITES.MCO') },
  { value: 'MLU', label: t('INBOX_MGMT.ADD.MERCADOLIBRE.SITES.MLU') },
  { value: 'MPE', label: t('INBOX_MGMT.ADD.MERCADOLIBRE.SITES.MPE') },
]);

const flows = computed(() => [
  {
    id: 'pre_sale',
    label: t('INBOX_MGMT.ADD.MERCADOLIBRE.FLOWS.PRE_SALE.TITLE'),
    description: t('INBOX_MGMT.ADD.MERCADOLIBRE.FLOWS.PRE_SALE.DESCRIPTION'),
  },
  {
    id: 'post_sale',
    label: t('INBOX_MGMT.ADD.MERCADOLIBRE.FLOWS.POST_SALE.TITLE'),
    description: t('INBOX_MGMT.ADD.MERCADOLIBRE.FLOWS.POST_SALE.DESCRIPTION'),
  },
]);

onMounted(() => {
  const urlParams = new URLSearchParams(window.location.search);
  if (urlParams.get('error_type') === 'site_mismatch') {
    errorMessage.value = t('INBOX_MGMT.ADD.MERCADOLIBRE.SITE_MISMATCH');
  } else if (urlParams.get('error_type')) {
    errorMessage.value = `${t('INBOX_MGMT.ADD.MERCADOLIBRE.ERROR_MESSAGE')} ${urlParams.get('error_message') || ''}`;
  }
  // Drop the error params so a reload lets the user try again
  window.history.replaceState({}, document.title, window.location.pathname);
});

const requestAuthorization = async () => {
  isRequestingAuthorization.value = true;
  try {
    const {
      data: { url },
    } = await mercadolibreClient.generateAuthorization({
      flow: flow.value,
      site_id: siteId.value,
    });
    window.location.href = url;
  } catch (error) {
    isRequestingAuthorization.value = false;
    useAlert(t('INBOX_MGMT.ADD.MERCADOLIBRE.ERROR_MESSAGE'));
  }
};
</script>

<template>
  <div class="h-full p-6 w-full max-w-full flex-shrink-0 flex-grow-0">
    <div
      class="flex flex-col gap-6 w-full max-w-2xl mx-auto px-8 py-10 rounded-2xl outline outline-1 outline-n-weak"
    >
      <div>
        <h6 class="text-2xl font-medium">
          {{ $t('INBOX_MGMT.ADD.MERCADOLIBRE.TITLE') }}
        </h6>
        <p class="pt-2 text-sm text-n-slate-11">
          {{ $t('INBOX_MGMT.ADD.MERCADOLIBRE.HELP') }}
        </p>
      </div>

      <p v-if="errorMessage" class="text-sm text-n-ruby-11">
        {{ errorMessage }}
      </p>

      <label class="flex flex-col gap-2 text-sm">
        <span class="font-medium">
          {{ $t('INBOX_MGMT.ADD.MERCADOLIBRE.SITE_LABEL') }}
        </span>
        <Select v-model="siteId" :options="sites" />
      </label>

      <div class="grid grid-cols-1 gap-4 sm:grid-cols-2">
        <RadioCard
          v-for="item in flows"
          :id="item.id"
          :key="item.id"
          :label="item.label"
          :description="item.description"
          :is-active="flow === item.id"
          @select="flow = item.id"
        />
      </div>

      <p class="text-sm text-n-slate-11">
        {{ $t('INBOX_MGMT.ADD.MERCADOLIBRE.LOGIN_HINT') }}
      </p>

      <Button
        lg
        icon="i-ri-shake-hands-line"
        :is-loading="isRequestingAuthorization"
        :disabled="isRequestingAuthorization"
        :label="$t('INBOX_MGMT.ADD.MERCADOLIBRE.CONNECT')"
        @click="requestAuthorization"
      />
    </div>
  </div>
</template>
