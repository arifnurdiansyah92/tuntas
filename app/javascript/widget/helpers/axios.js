import axios from 'axios';
import { APP_BASE_URL } from 'widget/helpers/constants';

export const API = axios.create({
  baseURL: APP_BASE_URL,
  withCredentials: false,
});

export const setHeader = (value, key = 'X-Auth-Token') => {
  API.defaults.headers.common[key] = value;
};

export const removeHeader = key => {
  delete API.defaults.headers.common[key];
};

// Sends the current visit id (helpers/visitSession) with every request; read per request because another tab can
// start the visit this one joins.
export const sendVisitHeader = (header, getVisitId) => {
  API.interceptors.request.use(config => {
    const visitId = getVisitId();
    if (visitId) config.headers[header] = visitId;
    return config;
  });
};
